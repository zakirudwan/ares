import 'dart:math';

import '../../l10n/app_localizations.dart';
import '../../l10n/app_localizations_en.dart';
import '../../src/rust/api/cert_model.dart' as rust_cm;
import '../../src/rust/frb_generated.dart' show RustLib;

T? _cm<T>(T Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

const _effortLevelNames = [
  'none',
  'minimal',
  'low',
  'medium',
  'high',
  'xhigh',
  'max',
  'ultra',
];
const _apiModeNames = [
  '',
  'chat_completions',
  'codex_responses',
  'anthropic_messages',
];

/// Provider, route and billing decisions that do not touch the network.
///
/// A route clamp is reported only when the gateway stamps both the picked
/// effort and a different wire effort. An empty wire means the route has not
/// said what it sends, so the pick is shown unchanged.
/// App-authored failure reasons; server detail is kept separate from UI copy.
enum ModelAdminFailure {
  chooseProvider,
  knownEffort,
  endpointNameRequired,
  endpointModelRequired,
  knownApiMode,
  endpointIdInvalid,
  endpointHttps,
  keyInvalid,
  responseShape,
  limitsRequired,
  routeRequired,
  routeUnique,
  routeDefaultInvalid,
  policyRequired,
  mixtureMissing,
  mixtureSlotsRequired,
  chatIdRequired,
  httpError,
  responseUnreadable,
  connectBeforeChange,
  operationUnavailable,
  keyRequired,
  keySaveFailed,
  keyClearRequired,
  keyClearFailed,
  endpointSaveFailed,
  endpointActivateFailed,
  accountsSecureRequired,
  accountsReadFailed,
  accountDisconnectFailed,
  accountNotDisconnectable,
  backendRequired,
  backendSaveFailed,
  routesSaveFailed,
  profileRouteRequired,
  profileRouteUnique,
  profileRouteDefaultInvalid,
  profileRoutesSaveFailed,
  limitsSaveFailed,
  mixtureSaveFailed,
  creditAmountRequired,
  chargeCheckFailed,
  reloadAmountsMissing,
  planRequired,
  planScheduledOnly,
  connectBeforeBilling,
  presetRequired,
  billingRefused,
  requestRefused,
  server,
}

class ModelAdminException implements Exception {
  final ModelAdminFailure reason;
  final int? statusCode;
  final String? serverMessage;
  const ModelAdminException(this.reason, {this.statusCode})
    : serverMessage = null;
  const ModelAdminException.server(this.serverMessage)
    : reason = ModelAdminFailure.server,
      statusCode = null;

  String localized(AppLocalizations l) => switch (reason) {
    ModelAdminFailure.chooseProvider => l.rel_admin_choose_provider,
    ModelAdminFailure.knownEffort => l.rel_admin_known_effort,
    ModelAdminFailure.endpointNameRequired =>
      l.rel_admin_endpoint_name_required,
    ModelAdminFailure.endpointModelRequired =>
      l.rel_admin_endpoint_model_required,
    ModelAdminFailure.knownApiMode => l.rel_admin_known_api_mode,
    ModelAdminFailure.endpointIdInvalid => l.rel_admin_endpoint_id_invalid,
    ModelAdminFailure.endpointHttps => l.rel_admin_endpoint_https,
    ModelAdminFailure.keyInvalid => l.rel_admin_key_invalid,
    ModelAdminFailure.responseShape => l.rel_admin_response_shape,
    ModelAdminFailure.limitsRequired => l.rel_admin_limits_required,
    ModelAdminFailure.routeRequired => l.rel_admin_route_required,
    ModelAdminFailure.routeUnique => l.rel_admin_route_unique,
    ModelAdminFailure.routeDefaultInvalid => l.rel_admin_route_default_invalid,
    ModelAdminFailure.policyRequired => l.rel_admin_policy_required,
    ModelAdminFailure.mixtureMissing => l.rel_admin_mixture_missing,
    ModelAdminFailure.mixtureSlotsRequired =>
      l.rel_admin_mixture_slots_required,
    ModelAdminFailure.chatIdRequired => l.rel_admin_chat_id_required,
    ModelAdminFailure.httpError => l.rel_admin_http_error(
      (statusCode ?? 0).toString(),
    ),
    ModelAdminFailure.responseUnreadable => l.rel_admin_response_unreadable,
    ModelAdminFailure.connectBeforeChange => l.rel_admin_connect_before_change,
    ModelAdminFailure.operationUnavailable => l.rel_admin_operation_unavailable,
    ModelAdminFailure.keyRequired => l.rel_admin_key_required,
    ModelAdminFailure.keySaveFailed => l.rel_admin_key_save_failed,
    ModelAdminFailure.keyClearRequired => l.rel_admin_key_clear_required,
    ModelAdminFailure.keyClearFailed => l.rel_admin_key_clear_failed,
    ModelAdminFailure.endpointSaveFailed => l.rel_admin_endpoint_save_failed,
    ModelAdminFailure.endpointActivateFailed =>
      l.rel_admin_endpoint_activate_failed,
    ModelAdminFailure.accountsSecureRequired =>
      l.rel_admin_accounts_secure_required,
    ModelAdminFailure.accountsReadFailed => l.rel_admin_accounts_read_failed,
    ModelAdminFailure.accountDisconnectFailed =>
      l.rel_admin_account_disconnect_failed,
    ModelAdminFailure.accountNotDisconnectable =>
      l.rel_admin_account_not_disconnectable,
    ModelAdminFailure.backendRequired => l.rel_admin_backend_required,
    ModelAdminFailure.backendSaveFailed => l.rel_admin_backend_save_failed,
    ModelAdminFailure.routesSaveFailed => l.rel_admin_routes_save_failed,
    ModelAdminFailure.profileRouteRequired =>
      l.rel_admin_profile_route_required,
    ModelAdminFailure.profileRouteUnique => l.rel_admin_profile_route_unique,
    ModelAdminFailure.profileRouteDefaultInvalid =>
      l.rel_admin_profile_route_default_invalid,
    ModelAdminFailure.profileRoutesSaveFailed =>
      l.rel_admin_profile_routes_save_failed,
    ModelAdminFailure.limitsSaveFailed => l.rel_admin_limits_save_failed,
    ModelAdminFailure.mixtureSaveFailed => l.rel_admin_mixture_save_failed,
    ModelAdminFailure.creditAmountRequired =>
      l.rel_admin_credit_amount_required,
    ModelAdminFailure.chargeCheckFailed => l.rel_admin_charge_check_failed,
    ModelAdminFailure.reloadAmountsMissing =>
      l.rel_admin_reload_amounts_missing,
    ModelAdminFailure.planRequired => l.rel_admin_plan_required,
    ModelAdminFailure.planScheduledOnly => l.rel_admin_plan_scheduled_only,
    ModelAdminFailure.connectBeforeBilling =>
      l.rel_admin_connect_before_billing,
    ModelAdminFailure.presetRequired => l.rel_admin_preset_required,
    ModelAdminFailure.billingRefused => l.rel_admin_billing_refused,
    ModelAdminFailure.requestRefused => l.rel_admin_request_refused,
    ModelAdminFailure.server => safeBillingMessage(serverMessage, l: l),
  };

  /// English compatibility rendering for non-UI callers and diagnostics.
  String get message => localized(AppLocalizationsEn());
  @override
  String toString() => message;
}

const reasoningEffortLevels = <String>{
  'none',
  'minimal',
  'low',
  'medium',
  'high',
  'xhigh',
  'max',
  'ultra',
};

const customEndpointApiModes = <String>{
  '',
  'chat_completions',
  'codex_responses',
  'anthropic_messages',
};

class EffortClamp {
  final String picked;
  final String wire;
  const EffortClamp(this.picked, this.wire);
}

EffortClamp? reasoningEffortClamp(String? effort, String? wire) {
  final picked = (effort ?? '').trim().toLowerCase();
  final sent = (wire ?? '').trim().toLowerCase();
  final pickedIndex = _effortLevelNames.indexOf(picked);
  final sentIndex = _effortLevelNames.indexOf(sent);
  final code = _cm(
    () => rust_cm.modelEffortClampPlan(
      pickedIndex: pickedIndex,
      sentIndex: sentIndex,
      sentEmpty: sent.isEmpty,
      equal: sent == picked,
    ),
  );
  if (code == 1 &&
      pickedIndex >= 0 &&
      pickedIndex < _effortLevelNames.length &&
      sentIndex >= 0 &&
      sentIndex < _effortLevelNames.length &&
      sent.isNotEmpty &&
      sent != picked) {
    return EffortClamp(
      _effortLevelNames[pickedIndex],
      _effortLevelNames[sentIndex],
    );
  }
  if (code == 0) return null;
  if (sent.isEmpty || sent == picked) return null;
  if (!reasoningEffortLevels.contains(picked) ||
      !reasoningEffortLevels.contains(sent)) {
    return null;
  }
  return EffortClamp(picked, sent);
}

class ModelPreset {
  final String? effort;
  final bool? fast;
  const ModelPreset({this.effort, this.fast});

  bool get isEmpty => effort == null && fast == null;
}

abstract class ModelPresetStore {
  ModelPreset? read(String provider, String model);
  Future<void> save(String provider, String model, ModelPreset preset);
}

class MemoryModelPresetStore implements ModelPresetStore {
  final Map<String, ModelPreset> values = {};

  static String keyFor(String provider, String model) =>
      '${provider.trim()}::${model.trim()}';

  @override
  ModelPreset? read(String provider, String model) =>
      values[keyFor(provider, model)];

  @override
  Future<void> save(String provider, String model, ModelPreset preset) async {
    final key = keyFor(provider, model);
    final saveCode =
        _cm(
          () => rust_cm.modelPresetSaveCode(
            providerTrimEmpty: provider.trim().isEmpty,
            modelTrimEmpty: model.trim().isEmpty,
            effortPresent: preset.effort != null,
            effortKnown:
                preset.effort != null &&
                reasoningEffortLevels.contains(preset.effort),
          ),
        ) ??
        -1;
    if (saveCode == 1 ||
        (saveCode < 0 && (provider.trim().isEmpty || model.trim().isEmpty))) {
      throw const ModelAdminException(ModelAdminFailure.chooseProvider);
    }
    if (saveCode == 2 ||
        (saveCode < 0 &&
            preset.effort != null &&
            !reasoningEffortLevels.contains(preset.effort))) {
      throw const ModelAdminException(ModelAdminFailure.knownEffort);
    }
    final previous = values[key] ?? const ModelPreset();
    values[key] = ModelPreset(
      effort:
          ((_cm(
                    () => rust_cm.modelPresetMergeCode(
                      newPresent: preset.effort != null,
                    ),
                  ) ??
                  (preset.effort != null ? 1 : 0)) ==
              1)
          ? preset.effort
          : previous.effort,
      fast:
          ((_cm(
                    () => rust_cm.modelPresetMergeCode(
                      newPresent: preset.fast != null,
                    ),
                  ) ??
                  (preset.fast != null ? 1 : 0)) ==
              1)
          ? preset.fast
          : previous.fast,
    );
  }
}

class ProviderKeyGroup {
  final String name;
  final String envKey;
  final String description;
  final bool saved;
  const ProviderKeyGroup({
    required this.name,
    required this.envKey,
    required this.description,
    required this.saved,
  });
}

bool _isKeyVar(String key, Map<String, dynamic> info) {
  final isPassword = info['is_password'] == true;
  final suffixApiKey = key.endsWith('_API_KEY');
  final suffixToken = key.endsWith('_TOKEN');
  final suffixKey = key.endsWith('_KEY');
  final code = _cm(
    () => rust_cm.modelIsKeyVarCode(
      isPassword: isPassword,
      suffixApiKey: suffixApiKey,
      suffixToken: suffixToken,
      suffixKey: suffixKey,
    ),
  );
  if (code != null && code >= 0 && code <= 1) return code == 1;
  return isPassword || suffixApiKey || suffixToken || suffixKey;
}

List<ProviderKeyGroup> providerKeyGroups(Map<String, dynamic> env) {
  final buckets = <String, List<MapEntry<String, Map<String, dynamic>>>>{};
  for (final entry in env.entries) {
    final info = entry.value;
    if (info is! Map || info['category'] != 'provider') continue;
    final row = Map<String, dynamic>.from(info);
    final rawName =
        (row['provider_label'] ?? row['provider'])?.toString() ?? '';
    final name = rawName.trim();
    final rowCode =
        _cm(
          () => rust_cm.modelProviderRowCode(
            isMap: true,
            categoryProvider: true,
            nameTrimmedEmpty: name.isEmpty,
            nameIsOther: name == 'Other',
            envKeyValid: RegExp(r'^[A-Z][A-Z0-9_]{0,127}$').hasMatch(entry.key),
          ),
        ) ??
        -1;
    if (rowCode == 0) continue;
    if (rowCode < 0) {
      if (name.isEmpty || name == 'Other') continue;
      if (!RegExp(r'^[A-Z][A-Z0-9_]{0,127}$').hasMatch(entry.key)) continue;
    }
    buckets.putIfAbsent(name, () => []).add(MapEntry(entry.key, row));
  }
  final groups = <ProviderKeyGroup>[];
  for (final bucket in buckets.entries) {
    final entries = bucket.value;
    final flags = <bool>[
      for (final entry in entries) ...[
        entry.value['provider_primary'] == true,
        entry.value['advanced'] == true,
        _isKeyVar(entry.key, entry.value),
      ],
    ];
    List<int>? primaryPlan = _cm(() => rust_cm.modelPrimaryPlan(flags: flags));
    if (primaryPlan == null || primaryPlan.isEmpty) {
      var best = -1;
      for (var pass = 0; pass < 3 && best < 0; pass++) {
        for (var i = 0; i < entries.length; i++) {
          final hit = switch (pass) {
            0 => flags[i * 3] && flags[i * 3 + 2],
            1 => !flags[i * 3 + 1] && flags[i * 3 + 2],
            _ => flags[i * 3 + 2],
          };
          if (hit) {
            best = i;
            break;
          }
        }
      }
      primaryPlan = [best];
    }
    if (primaryPlan[0] < 0) continue;
    final primary = entries[primaryPlan[0]];
    groups.add(
      ProviderKeyGroup(
        name: bucket.key,
        envKey: primary.key,
        description: primary.value['description']?.toString() ?? '',
        saved:
            ((_cm(
                  () => rust_cm.modelSavedCode(
                    isSet: [
                      for (final entry in entries)
                        entry.value['is_set'] == true,
                    ],
                  ),
                ) ??
                (entries.any((entry) => entry.value['is_set'] == true)
                    ? 1
                    : 0)) ==
            1),
      ),
    );
  }
  groups.sort((a, b) => a.name.compareTo(b.name));
  return groups;
}

class NamedEndpoint {
  final String id;
  final String name;
  final String baseUrl;
  final String model;
  final String apiMode;
  final bool current;
  final bool hasKey;
  const NamedEndpoint({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    required this.apiMode,
    required this.current,
    required this.hasKey,
  });
}

class EndpointDraft {
  final String? id;
  final String name;
  final String baseUrl;
  final String model;
  final String apiMode;
  final String? apiKey;
  final bool discoverModels;
  final bool makeDefault;
  const EndpointDraft({
    required this.name,
    required this.baseUrl,
    required this.model,
    required this.apiMode,
    this.id,
    this.apiKey,
    this.discoverModels = true,
    this.makeDefault = false,
  });
}

const endpointCredentialQueryKeys = <String>{
  'api_key',
  'token',
  'key',
  'secret',
  'password',
};

/// Query credentials are rejected the same way `user:pass@` is: the draft is
/// not saved. A query that cannot be decoded is rejected too, because a
/// credential could be hiding in it.
int _apiModeCode(Object? value) {
  final code = _cm(
    () => rust_cm.modelApiModeCode(
      valueIsString: value is String,
      apiModeIndex: value is String ? _apiModeNames.indexOf(value) : -1,
    ),
  );
  if (code != null && code >= -1 && code <= 3) return code;
  return customEndpointApiModes.contains(value)
      ? _apiModeNames.indexOf(value as String)
      : -1;
}

bool endpointQueryHasCredential(Uri uri) {
  try {
    final names = uri.queryParameters.keys.toList();
    final code = _cm(
      () => rust_cm.modelQueryCredentialCode(
        nameMatches: [
          for (final name in names)
            endpointCredentialQueryKeys.contains(name.toLowerCase()),
        ],
        decodeError: false,
      ),
    );
    if (code != null && code >= 0) return code == 1;
    for (final name in names) {
      if (endpointCredentialQueryKeys.contains(name.toLowerCase())) {
        return true;
      }
    }
  } on FormatException {
    return true;
  }
  return false;
}

void validateEndpointDraft(EndpointDraft draft) {
  final uri0 = Uri.tryParse(draft.baseUrl.trim());
  final host0 = uri0?.host.toLowerCase() ?? '';
  final key0 = draft.apiKey?.trim();
  final name0 = draft.name.trim();
  final model0 = draft.model.trim();
  final queryCredential0 = uri0 != null && endpointQueryHasCredential(uri0);
  final validateCode =
      _cm(
        () => rust_cm.modelEndpointValidateCode(
          nameTrimEmpty: name0.isEmpty,
          nameTrimmedLen: name0.length,
          nameHasCrlf: name0.contains(RegExp(r'[\r\n]')),
          modelTrimEmpty: model0.isEmpty,
          modelTrimmedLen: model0.length,
          apiModeKnown: customEndpointApiModes.contains(draft.apiMode),
          idPresent: draft.id != null,
          idValid:
              draft.id != null &&
              RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(draft.id!),
          uriOk: uri0 != null,
          hasScheme: uri0?.hasScheme ?? false,
          scheme: uri0?.scheme == 'https'
              ? 1
              : uri0?.scheme == 'http'
              ? 2
              : 0,
          hostEmpty: host0.isEmpty,
          loopback:
              host0 == 'localhost' || host0 == '127.0.0.1' || host0 == '::1',
          userinfoPresent: uri0?.userInfo.isNotEmpty ?? false,
          queryCredential: queryCredential0,
          keyPresent: key0 != null,
          keyTrimmedLen: key0?.length ?? 0,
          keyHasLf: key0?.contains('\n') ?? false,
        ),
      ) ??
      -1;
  if (validateCode >= 0 && validateCode <= 6) {
    if (validateCode == 0) return;
    throw ModelAdminException(switch (validateCode) {
      1 => ModelAdminFailure.endpointNameRequired,
      2 => ModelAdminFailure.endpointModelRequired,
      3 => ModelAdminFailure.knownApiMode,
      4 => ModelAdminFailure.endpointIdInvalid,
      5 => ModelAdminFailure.endpointHttps,
      _ => ModelAdminFailure.keyInvalid,
    });
  }
  final name = draft.name.trim();
  final model = draft.model.trim();
  if (name.isEmpty || name.length > 128 || name.contains(RegExp(r'[\r\n]'))) {
    throw const ModelAdminException(ModelAdminFailure.endpointNameRequired);
  }
  if (model.isEmpty || model.length > 256) {
    throw const ModelAdminException(ModelAdminFailure.endpointModelRequired);
  }
  if (!customEndpointApiModes.contains(draft.apiMode)) {
    throw const ModelAdminException(ModelAdminFailure.knownApiMode);
  }
  if (draft.id != null &&
      !RegExp(r'^[A-Za-z0-9_.:-]{1,128}$').hasMatch(draft.id!)) {
    throw const ModelAdminException(ModelAdminFailure.endpointIdInvalid);
  }
  final uri = Uri.tryParse(draft.baseUrl.trim());
  final host = uri?.host.toLowerCase() ?? '';
  final loopback = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  if (uri == null ||
      !uri.hasScheme ||
      host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      queryCredential0 ||
      (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback))) {
    throw const ModelAdminException(ModelAdminFailure.endpointHttps);
  }
  final key = draft.apiKey?.trim();
  if (key != null &&
      key.isNotEmpty &&
      (key.length > 4096 || key.contains('\n'))) {
    throw const ModelAdminException(ModelAdminFailure.keyInvalid);
  }
}

Map<String, dynamic> endpointRequestBody(EndpointDraft draft) {
  validateEndpointDraft(draft);
  final key = draft.apiKey?.trim();
  final bodyPlan =
      _cm(
        () => rust_cm.modelEndpointBodyPlan(
          idPresent: draft.id != null,
          keyTrimmedLen: key?.length ?? 0,
        ),
      ) ??
      [draft.id != null, key != null && key.isNotEmpty];
  return {
    if (bodyPlan[0]) 'id': draft.id,
    'name': draft.name.trim(),
    'base_url': draft.baseUrl.trim(),
    'model': draft.model.trim(),
    'api_mode': draft.apiMode,
    'discover_models': draft.discoverModels,
    'make_default': draft.makeDefault,
    if (bodyPlan[1]) 'api_key': key,
  };
}

List<NamedEndpoint> namedEndpoints(Map<String, dynamic> body) {
  final rows = body['endpoints'];
  if ((_cm(() => rust_cm.modelResponseShapeCode(isList: rows is List)) ??
          (rows is List ? 0 : 1)) ==
      1) {
    throw const ModelAdminException(ModelAdminFailure.responseShape);
  }
  return [
    for (final row in rows as List)
      if (row is Map &&
          ((_cm(
                    () => rust_cm.modelNamedRowCode(
                      isMap: true,
                      idString: row['id'] is String,
                      nameString: row['name'] is String,
                      baseUrlString: row['base_url'] is String,
                      modelString: row['model'] is String,
                    ),
                  ) ??
                  (row['id'] is String &&
                          row['name'] is String &&
                          row['base_url'] is String &&
                          row['model'] is String
                      ? 1
                      : 0)) ==
              1))
        NamedEndpoint(
          id: row['id'] as String,
          name: row['name'] as String,
          baseUrl: row['base_url'] as String,
          model: row['model'] as String,
          apiMode: () {
            final code = _apiModeCode(row['api_mode']);
            if (code >= 0) return _apiModeNames[code];
            return customEndpointApiModes.contains(row['api_mode'])
                ? row['api_mode'] as String
                : '';
          }(),
          current: row['is_current'] == true,
          hasKey: row['has_api_key'] == true,
        ),
  ];
}

class EndpointTestResult {
  final bool reachable;
  final String? serverMessage;
  final bool answered;
  final String transport;
  final List<String> models;
  const EndpointTestResult({
    required this.reachable,
    required this.serverMessage,
    required this.answered,
    required this.transport,
    required this.models,
  });

  String localizedMessage(AppLocalizations l) =>
      serverMessage ??
      (answered
          ? l.rel_admin_endpoint_answered
          : l.rel_admin_endpoint_no_answer);
  String get message => localizedMessage(AppLocalizationsEn());
}

EndpointTestResult endpointTestResult(Map<String, dynamic> body) {
  final models = body['models'];
  final plan =
      _cm(
        () => rust_cm.modelEndpointTestPlan(
          reachableTrue: body['reachable'] == true,
          okFalse: body['ok'] == false,
          messageTrimNonempty:
              body['message']?.toString().trim().isNotEmpty == true,
        ),
      ) ??
      [
        body['reachable'] == true && body['ok'] != false,
        body['reachable'] == true,
        body['message']?.toString().trim().isNotEmpty == true,
      ];
  final transportCode = _apiModeCode(body['transport_checked']);
  return EndpointTestResult(
    reachable: plan[0],
    answered: plan[1],
    serverMessage: plan[2] ? body['message'].toString() : null,
    transport: transportCode >= 0
        ? _apiModeNames[transportCode]
        : customEndpointApiModes.contains(body['transport_checked'])
        ? body['transport_checked'] as String
        : '',
    models: models is List
        ? [
            for (final model in models)
              if (model is String) model,
          ]
        : const [],
  );
}

class ProviderAccountRow {
  final String id;
  final String name;
  final bool loggedIn;
  final bool disconnectable;
  const ProviderAccountRow({
    required this.id,
    required this.name,
    required this.loggedIn,
    required this.disconnectable,
  });
}

List<ProviderAccountRow> providerAccounts(Map<String, dynamic> body) {
  final rows = body['providers'];
  if ((_cm(() => rust_cm.modelResponseShapeCode(isList: rows is List)) ??
          (rows is List ? 0 : 1)) ==
      1) {
    throw const ModelAdminException(ModelAdminFailure.responseShape);
  }
  return [
    for (final row in rows as List)
      if (row is Map &&
          ((_cm(
                    () => rust_cm.modelAccountRowCode(
                      isMap: true,
                      idIsString: row['id'] is String,
                      idValid:
                          row['id'] is String &&
                          RegExp(
                            r'^[a-zA-Z0-9_-]{1,128}$',
                          ).hasMatch(row['id'] as String),
                      nameString: row['name'] is String,
                    ),
                  ) ??
                  (row['id'] is String &&
                          RegExp(
                            r'^[a-zA-Z0-9_-]{1,128}$',
                          ).hasMatch(row['id'] as String) &&
                          row['name'] is String
                      ? 1
                      : 0)) ==
              1))
        ProviderAccountRow(
          id: row['id'] as String,
          name: row['name'] as String,
          loggedIn:
              ((_cm(
                    () => rust_cm.modelLoggedInCode(
                      statusIsMap: row['status'] is Map,
                      loggedInTrue:
                          row['status'] is Map &&
                          row['status']['logged_in'] == true,
                    ),
                  ) ??
                  (row['status'] is Map && row['status']['logged_in'] == true
                      ? 1
                      : 0)) ==
              1),
          disconnectable: row['disconnectable'] == true,
        ),
  ];
}

class DelegationLimits {
  final int? maxIterations;
  final int? maxConcurrentChildren;
  final int? childTimeoutSeconds;
  final String? reasoningEffort;
  const DelegationLimits({
    this.maxIterations,
    this.maxConcurrentChildren,
    this.childTimeoutSeconds,
    this.reasoningEffort,
  });
}

int? _boundedInt(Object? value, int max) {
  if (value is! int) {
    final parsed = int.tryParse(value?.toString() ?? '');
    final plan = _cm(
      () => rust_cm.modelBoundedIntPlan(
        parsedPresent: parsed != null,
        parsedValue: parsed ?? 0,
        max: max,
      ),
    );
    if (plan != null && plan.isNotEmpty && plan[0] >= 0) {
      if (plan[0] == 0) return null;
      if (plan.length > 1 &&
          plan[1] >= 1 &&
          plan[1] <= max &&
          plan[1] == parsed) {
        return plan[1];
      }
    }
    if (parsed == null || parsed < 1 || parsed > max) return null;
    return parsed;
  }
  if (value < 1 || value > max) return null;
  return value;
}

DelegationLimits delegationLimitsFromConfig(Map<String, dynamic> body) {
  final root = body['config'] is Map
      ? Map<String, dynamic>.from(body['config'] as Map)
      : body;
  final delegation = root['delegation'];
  if (delegation is! Map) return const DelegationLimits();
  final effortRaw = delegation['reasoning_effort']?.toString();
  final effortCode =
      _cm(
        () => rust_cm.modelDelegationEffortCode(
          present: effortRaw != null,
          effortIndex: effortRaw == null
              ? -1
              : _effortLevelNames.indexOf(effortRaw.trim().toLowerCase()),
        ),
      ) ??
      -2;
  final effort = effortCode >= 0 && effortCode < _effortLevelNames.length
      ? _effortLevelNames[effortCode]
      : effortCode == -1
      ? null
      : effortRaw?.trim().toLowerCase();
  return DelegationLimits(
    maxIterations: _boundedInt(delegation['max_iterations'], 10000),
    maxConcurrentChildren: _boundedInt(
      delegation['max_concurrent_children'],
      10000,
    ),
    childTimeoutSeconds: _boundedInt(
      delegation['child_timeout_seconds'],
      86400,
    ),
    reasoningEffort: effort != null && reasoningEffortLevels.contains(effort)
        ? effort
        : null,
  );
}

Map<String, dynamic> delegationLimitsPatch(DelegationLimits limits) {
  final iterations = limits.maxIterations;
  final children = limits.maxConcurrentChildren;
  final timeout = limits.childTimeoutSeconds;
  final patchCode =
      _cm(
        () => rust_cm.modelLimitsPatchCode(
          iterationsPresent: iterations != null,
          childrenPresent: children != null,
          timeoutPresent: timeout != null,
          effortPresent: limits.reasoningEffort != null,
          effortKnown:
              limits.reasoningEffort != null &&
              reasoningEffortLevels.contains(limits.reasoningEffort),
        ),
      ) ??
      (iterations == null || children == null || timeout == null
          ? 1
          : limits.reasoningEffort != null &&
                !reasoningEffortLevels.contains(limits.reasoningEffort)
          ? 2
          : 0);
  if (patchCode == 1) {
    throw const ModelAdminException(ModelAdminFailure.limitsRequired);
  }
  if (patchCode == 2) {
    throw const ModelAdminException(ModelAdminFailure.knownEffort);
  }
  return {
    'max_iterations': iterations,
    'max_concurrent_children': children,
    'child_timeout_seconds': timeout,
    if (limits.reasoningEffort != null)
      'reasoning_effort': limits.reasoningEffort,
  };
}

Map<String, dynamic> modelRouteBody({
  required List<Map<String, dynamic>> routes,
  required String? defaultRoute,
}) {
  final names = <String>{};
  final options = <Map<String, dynamic>>[];
  for (final route in routes) {
    final copy = Map<String, dynamic>.from(route);
    String trimmedRouteValue(Object? rawValue) {
      final raw = rawValue?.toString() ?? '';
      final trimmed = raw.trim();
      final leading = raw.length - raw.trimLeft().length;
      final start = _cm(
        () => rust_cm.modelRouteTrimPlan(
          rawLen: raw.length,
          trimmedLen: trimmed.length,
          leadingTrimCount: leading,
        ),
      );
      if (start != null &&
          start >= 0 &&
          start + trimmed.length <= raw.length &&
          raw.substring(start, start + trimmed.length) == trimmed) {
        return raw.substring(start, start + trimmed.length);
      }
      return trimmed;
    }

    final name = trimmedRouteValue(copy['name']);
    final model = trimmedRouteValue(copy['model']);
    final effortRaw = copy['reasoning_effort']?.toString();
    final effortTrimmed = effortRaw?.trim() ?? '';
    final routeCode =
        _cm(
          () => rust_cm.modelRouteRowCode(
            nameValid: RegExp(r'^[A-Za-z0-9_.:-]{1,64}$').hasMatch(name),
            modelTrimEmpty: model.isEmpty,
            effortPresent: copy['reasoning_effort'] != null,
            effortTrimEmpty:
                copy['reasoning_effort'] != null && effortTrimmed.isEmpty,
            effortKnown:
                copy['reasoning_effort'] != null &&
                effortTrimmed.isNotEmpty &&
                reasoningEffortLevels.contains(effortTrimmed.toLowerCase()),
          ),
        ) ??
        -1;
    if (routeCode == 1 ||
        (routeCode < 0 &&
            (!RegExp(r'^[A-Za-z0-9_.:-]{1,64}$').hasMatch(name) ||
                model.isEmpty))) {
      throw const ModelAdminException(ModelAdminFailure.routeRequired);
    }
    if (!names.add(name)) {
      throw const ModelAdminException(ModelAdminFailure.routeUnique);
    }
    copy['name'] = name;
    copy['model'] = model;
    final normalizedEffort = effortRaw?.trim().toLowerCase();
    final effortAction = _cm(
      () => rust_cm.modelRouteEffortPlan(
        present: copy['reasoning_effort'] != null,
        normalizedEmpty:
            copy['reasoning_effort'] != null &&
            (normalizedEffort?.isEmpty ?? true),
      ),
    );
    final effort = effortAction == 0
        ? null
        : effortAction == 1
        ? normalizedEffort
        : normalizedEffort;
    if (effort == null || effort.isEmpty) {
      copy.remove('reasoning_effort');
    } else if (routeCode == 2 ||
        (routeCode < 0 && !reasoningEffortLevels.contains(effort))) {
      throw const ModelAdminException(ModelAdminFailure.knownEffort);
    } else {
      copy['reasoning_effort'] = effort;
    }
    options.add(copy);
  }
  if (defaultRoute != null && !names.contains(defaultRoute)) {
    throw const ModelAdminException(ModelAdminFailure.routeDefaultInvalid);
  }
  return {'options': options, 'default': defaultRoute};
}

Map<String, dynamic> editActiveMixture(
  Map<String, dynamic> source, {
  required bool enabled,
  required String policy,
  required Map<String, dynamic> aggregator,
  required List<Map<String, dynamic>> references,
}) {
  final copy = _jsonMap(source);
  final presets = copy['presets'];
  final active = copy['active_preset']?.toString() ?? '';
  bool complete(Map slot) {
    final provider = slot['provider']?.toString().trim() ?? '';
    final model = slot['model']?.toString().trim() ?? '';
    return ((_cm(
              () => rust_cm.modelSlotCompleteCode(
                providerNonempty: provider.isNotEmpty,
                modelNonempty: model.isNotEmpty,
              ),
            ) ??
            (provider.isNotEmpty && model.isNotEmpty ? 1 : 0)) ==
        1);
  }

  final aggregatorComplete = complete(aggregator);
  final anyReferenceIncomplete = references.any((slot) => !complete(slot));
  final mixtureCode =
      _cm(
        () => rust_cm.modelMixtureCode(
          policyCode: policy == 'loud'
              ? 0
              : policy == 'silent'
              ? 1
              : -1,
          presetsIsMap: presets is Map,
          activeNonempty: active.isNotEmpty,
          activePresetIsMap: presets is Map && presets[active] is Map,
          aggregatorComplete: aggregatorComplete,
          referencesEmpty: references.isEmpty,
          anyReferenceIncomplete: anyReferenceIncomplete,
        ),
      ) ??
      (policy != 'loud' && policy != 'silent'
          ? 1
          : presets is! Map || active.isEmpty || presets[active] is! Map
          ? 2
          : !aggregatorComplete || references.isEmpty || anyReferenceIncomplete
          ? 3
          : 0);
  if (mixtureCode == 1) {
    throw const ModelAdminException(ModelAdminFailure.policyRequired);
  }
  if (mixtureCode == 2) {
    throw const ModelAdminException(ModelAdminFailure.mixtureMissing);
  }

  final preset = Map<String, dynamic>.from(presets[active] as Map);
  final nextAggregator = Map<String, dynamic>.from(aggregator);
  final nextReferences = [
    for (final reference in references) Map<String, dynamic>.from(reference),
  ];
  if (mixtureCode == 3) {
    throw const ModelAdminException(ModelAdminFailure.mixtureSlotsRequired);
  }
  preset['enabled'] = enabled;
  preset['degraded_reference_policy'] = policy;
  preset['aggregator'] = nextAggregator;
  preset['reference_models'] = nextReferences;
  presets[active] = preset;
  copy['enabled'] = enabled;
  copy['degraded_reference_policy'] = policy;
  copy['aggregator'] = nextAggregator;
  copy['reference_models'] = nextReferences;
  return copy;
}

Map<String, dynamic> _jsonMap(Map<String, dynamic> source) {
  final copy = <String, dynamic>{};
  for (final entry in source.entries) {
    copy[entry.key] = _jsonValue(entry.value);
  }
  return copy;
}

Object? _jsonValue(Object? value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _jsonValue(entry.value),
    };
  }
  if (value is List) return [for (final item in value) _jsonValue(item)];
  return value;
}

/// Desktop allows a charge only when the account is signed in, remote
/// spending is on, and a card or payment method is on file.
bool chargeAccountReady(Map<String, dynamic> state) =>
    ((_cm(
          () => rust_cm.modelChargeReadyCode(
            ok: state['ok'] == true,
            loggedIn: state['logged_in'] == true,
            canCharge: state['can_charge'] == true,
            cliBilling: state['cli_billing_enabled'] == true,
            paymentMethodIsMap: state['payment_method'] is Map,
            cardIsMap: state['card'] is Map,
          ),
        ) ??
        (state['ok'] == true &&
                state['logged_in'] == true &&
                state['can_charge'] == true &&
                state['cli_billing_enabled'] == true &&
                (state['payment_method'] is Map || state['card'] is Map)
            ? 1
            : 0)) ==
    1);

bool creditsPurchasable(Map<String, dynamic> state) {
  final presets = state['charge_presets'];
  return ((_cm(
            () => rust_cm.modelCreditsCode(
              ready: chargeAccountReady(state),
              presetsIsList: presets is List,
              presetLens: presets is List
                  ? [
                      for (final amount in presets)
                        amount is String ? amount.length : 0,
                    ]
                  : const [],
            ),
          ) ??
          (chargeAccountReady(state) &&
                  presets is List &&
                  presets.any((amount) => amount is String && amount.isNotEmpty)
              ? 1
              : 0)) ==
      1);
}

/// In-app auto-reload edits use the same charge gates. A distinct saved card
/// stays on the portal, matching Desktop.
bool autoReloadEditable(Map<String, dynamic> state) {
  final reload = state['auto_reload'];
  final card = reload is Map ? reload['card'] : null;
  return ((_cm(
            () => rust_cm.modelAutoReloadCode(
              ready: chargeAccountReady(state),
              reloadIsMap: reload is Map,
              cardIsMap: card is Map,
              kindDistinct: card is Map && card['kind'] == 'distinct',
            ),
          ) ??
          (chargeAccountReady(state) &&
                  !(reload is Map && card is Map && card['kind'] == 'distinct')
              ? 1
              : 0)) ==
      1);
}

const fallbackBillingPortalUrl = 'https://portal.nousresearch.com/billing';

String billingPortalUrl(Map<String, dynamic>? state) {
  final raw = state?['portal_url']?.toString().trim() ?? '';
  final uri = Uri.tryParse(raw);
  if ((_cm(
            () => rust_cm.modelPortalCode(
              uriOk: uri != null,
              hasScheme: uri?.hasScheme ?? false,
              schemeHttps: uri?.scheme == 'https',
              hostEmpty: uri?.host.isEmpty ?? true,
              userinfoPresent: uri?.userInfo.isNotEmpty ?? false,
              queryCredential: uri != null && endpointQueryHasCredential(uri),
            ),
          ) ??
          (uri != null &&
                  uri.hasScheme &&
                  uri.scheme == 'https' &&
                  uri.host.isNotEmpty &&
                  uri.userInfo.isEmpty &&
                  !endpointQueryHasCredential(uri)
              ? 1
              : 0)) !=
      1) {
    return fallbackBillingPortalUrl;
  }
  return uri.toString();
}

bool planChangeCanCommit(String? effect) =>
    ((_cm(
          () => rust_cm.modelPlanCommitCode(
            effectIsScheduled: effect == 'scheduled',
          ),
        ) ??
        (effect == 'scheduled' ? 1 : 0)) ==
    1);

/// Team plans are changed on the portal. Personal plans still need the
/// gateway's can_change_plan flag.
bool plansChangeInApp(Map<String, dynamic>? subscription) =>
    ((_cm(
          () => rust_cm.modelPlansChangeCode(
            canChange: subscription?['can_change_plan'] == true,
            contextTeam: subscription?['context'] == 'team',
          ),
        ) ??
        (subscription?['can_change_plan'] == true &&
                subscription?['context'] != 'team'
            ? 1
            : 0)) ==
    1);

const chargePollInterval = Duration(seconds: 2);
const chargePollCap = Duration(minutes: 5);
const chargePollMaxRetryAfter = Duration(seconds: 30);

/// English compatibility rendering; UI uses the shared catalogue.
String get chargeOutcomeUnknownMessage =>
    AppLocalizationsEn().rel_admin_charge_unknown;

const _ambiguousChargeErrors = <String>{
  'insufficient_scope',
  'remote_spending_revoked',
  'session_revoked',
};

const _retryChargeErrors = <String>{
  'endpoint_unavailable',
  'internal_error',
  'network_error',
  'rate_limited',
  'stripe_unavailable',
  'temporarily_unavailable',
};

/// A thrown timeout or transport error means the charge may have been
/// accepted. A typed gateway refusal is a definite answer.
bool chargeSendIsAmbiguous(Object error) {
  if (error is ModelAdminException) {
    return ((_cm(
              () => rust_cm.modelAmbiguousCode(
                isModelAdminException: true,
                needleFlags: const [],
              ),
            ) ??
            0) ==
        1);
  }
  final text = error.toString().toLowerCase();
  const needles = [
    'timeout',
    'timed out',
    'socketexception',
    'clientexception',
    'connection closed',
    'connection reset',
    'connection refused',
    'failed host lookup',
    'handshakeexception',
    'network is unreachable',
  ];
  final flags = [for (final needle in needles) text.contains(needle)];
  return ((_cm(
            () => rust_cm.modelAmbiguousCode(
              isModelAdminException: false,
              needleFlags: flags,
            ),
          ) ??
          (flags.any((flag) => flag) ? 1 : 0)) ==
      1);
}

/// `settled` and `failed` are terminal. `unknown` must not start a second
/// charge. `pending` keeps polling.
String classifyChargeStatus(Map<String, dynamic> status) {
  final error = (status['error'] ?? '').toString();
  final statusText = status['status']?.toString() ?? '';
  final code =
      _cm(
        () => rust_cm.modelChargeStatusCode(
          okFalse: status['ok'] == false,
          errorCode: _ambiguousChargeErrors.contains(error)
              ? 0
              : _retryChargeErrors.contains(error)
              ? 1
              : 2,
          statusCode: statusText == 'settled'
              ? 0
              : statusText == 'failed'
              ? 1
              : 2,
        ),
      ) ??
      -1;
  if (code >= 0 && code <= 3) {
    return switch (code) {
      0 => 'unknown',
      3 => 'settled',
      2 => 'failed',
      _ => 'pending',
    };
  }
  if (status['ok'] == false) {
    if (_ambiguousChargeErrors.contains(error)) return 'unknown';
    if (_retryChargeErrors.contains(error)) return 'pending';
    return 'failed';
  }
  switch (status['status']?.toString()) {
    case 'settled':
      return 'settled';
    case 'failed':
      return 'failed';
    default:
      return 'pending';
  }
}

Duration chargeStatusWait(Map<String, dynamic> status) {
  final raw = status['retry_after'];
  final seconds = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}');
  final plan =
      _cm(
        () => rust_cm.modelChargeWaitPlan(
          okFalse: status['ok'] == false,
          errorIsRetry: _retryChargeErrors.contains(
            (status['error'] ?? '').toString(),
          ),
          seconds: seconds ?? 0,
          secondsOk: seconds != null,
        ),
      ) ??
      -1;
  if (plan >= 0 && plan <= 30000) return Duration(milliseconds: plan);
  if (status['ok'] == false &&
      _retryChargeErrors.contains((status['error'] ?? '').toString())) {
    final milliseconds = ((seconds ?? 5) * 1000).round();
    if (milliseconds <= 0) return Duration.zero;
    if (milliseconds > chargePollMaxRetryAfter.inMilliseconds) {
      return chargePollMaxRetryAfter;
    }
    return Duration(milliseconds: milliseconds);
  }
  return chargePollInterval;
}

String safeBillingMessage(Object? message, {AppLocalizations? l}) {
  final text = message?.toString().trim() ?? '';
  if ((_cm(
            () => rust_cm.modelSafeMessageCode(
              trimmedEmpty: text.isEmpty,
              containsHttp: text.contains('http'),
              trimmedLen: text.length,
            ),
          ) ??
          (text.isNotEmpty && !text.contains('http') && text.length <= 240
              ? 1
              : 0)) !=
      1) {
    return (l ?? AppLocalizationsEn()).rel_admin_billing_refused;
  }
  return text;
}

String newIdempotencyKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String checkedSessionId(String value) {
  final id = value.trim();
  if ((_cm(
            () => rust_cm.modelSessionIdCode(
              trimmedLen: id.length,
              hasWhitespace: id.contains(RegExp(r'\s')),
            ),
          ) ??
          (id.isNotEmpty && id.length <= 256 && !id.contains(RegExp(r'\s'))
              ? 1
              : 0)) !=
      1) {
    throw const ModelAdminException(ModelAdminFailure.chatIdRequired);
  }
  return id;
}
