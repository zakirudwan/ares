import 'dart:convert';

import '../../l10n/app_localizations.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/push_root_scan.dart' as rust_push;
import '../../src/rust/frb_generated.dart' show RustLib;
import 'connection_manager.dart';

bool _rustPushInitStarted = false;

void _rustPushFallbackInit() {
  if (_rustPushInitStarted) return;
  _rustPushInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

/// All requests use the existing dashboard login/cookie/proxy/token ladder.
/// Subscriber keys come exclusively from the native connector, never VAPID.
class MobilePushApi {
  MobilePushApi(this.client, {this.localizations});
  final DashboardClient client;
  final AppLocalizations? localizations;
  AppLocalizations get strings => localizations ?? serviceStrings;
  static const prefix = 'plugins/mobile-push';

  static bool validIdentifier(Object? value, {int maxLength = 200}) {
    try {
      return rust_push.pushValidIdentifierCode(
            value: value is String ? value : null,
            maxLength: maxLength,
          ) ==
          1;
    } catch (_) {
      _rustPushFallbackInit();
      return value is String &&
          value.isNotEmpty &&
          value.length <= maxLength &&
          RegExp(r'[A-Za-z0-9_.:@-]+').stringMatch(value) == value;
    }
  }

  /// Missing scope is the legacy exact allowlist, never an implicit upgrade.
  static String sessionScope(Map<String, dynamic> state) {
    final scope = state['session_scope'] ?? 'explicit';
    final ids = state['sessions'];
    int? code;
    try {
      code = rust_push.pushSessionScopeCode(
        scope: scope is String ? scope : '',
        idsIsList: ids is List,
        ids: ids is List
            ? [for (final id in ids) id is String ? id : '']
            : const [],
      );
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (code != null) {
      if (code == -1) {
        throw const FormatException('Invalid sealed push session scope.');
      }
      return code == 1 ? 'authorized' : 'explicit';
    }
    final valid =
        ids is List &&
        switch (scope) {
          'authorized' => ids.isEmpty,
          'explicit' =>
            ids.isNotEmpty && ids.length <= 128 && ids.every(validIdentifier),
          _ => false,
        };
    if (!valid) {
      throw const FormatException('Invalid sealed push session scope.');
    }
    return scope as String;
  }

  // Explicit on EVERY operation, including retries/revokes/event reads. Merely
  // constructing DashboardClient(gatewayProfile: ...) does not scope generic HTTP.
  Map<String, String> _query([Map<String, String> extra = const {}]) => {
    'profile': ?client.gatewayProfile,
    ...extra,
  };

  /// Validate every supplied token before deduplication; never trim/drop one.
  static List<String> validateSessionIds(
    List<String> sessions, {
    AppLocalizations? localizations,
  }) {
    List<String>? plan;
    try {
      plan = rust_push.pushValidateSessionIdsPlan(sessions: sessions);
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (plan != null) {
      if (plan.first == '-1') {
        throw StateError(
          (localizations ?? serviceStrings).rel_svc_push_api_select_sessions,
        );
      }
      return plan.sublist(1);
    }
    if (sessions.isEmpty ||
        sessions.length > 128 ||
        sessions.any((id) => !validIdentifier(id))) {
      throw StateError(
        (localizations ?? serviceStrings).rel_svc_push_api_select_sessions,
      );
    }
    return sessions.toSet().toList();
  }

  Future<Map<String, dynamic>> capabilities({bool authorized = false}) async {
    final result = await client.apiGet(
      '$prefix/capabilities',
      queryParameters: _query(),
    );
    final key = result['vapid_public_key'];
    int? gate;
    try {
      gate = rust_push.pushCapabilitiesGateCode(
        schemaIsOne: result['schema'] == 1,
        fenceIsOne: result['registration_fence'] == 1,
        enabledTrue: result['enabled'] == true,
        transportsIsList: result['transports'] is List,
        transportsHasWebpush:
            result['transports'] is List &&
            (result['transports'] as List).contains('webpush'),
        key: key is String ? key : null,
      );
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (gate != null
        ? gate == 0
        : result['schema'] != 1 ||
              result['registration_fence'] != 1 ||
              result['enabled'] != true ||
              result['transports'] is! List ||
              !(result['transports'] as List).contains('webpush') ||
              key is! String ||
              !RegExp(r'^[A-Za-z0-9_-]{87}$').hasMatch(key)) {
      throw FormatException(strings.rel_svc_push_api_unavailable);
    }
    final bytes = base64Url.decode(base64Url.normalize(key));
    if (bytes.length != 65 || bytes.first != 4) {
      throw FormatException(strings.rel_svc_push_api_invalid_vapid);
    }
    int? modes;
    try {
      modes = rust_push.pushAuthorizedModesCode(
        authorized: authorized,
        modesIsList: result['session_scope_modes'] is List,
        modesHasAuthorized:
            result['session_scope_modes'] is List &&
            (result['session_scope_modes'] as List).contains('authorized'),
      );
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (modes != null
        ? modes == 0
        : authorized &&
              (result['session_scope_modes'] is! List ||
                  !(result['session_scope_modes'] as List).contains(
                    'authorized',
                  ))) {
      throw FormatException(strings.rel_svc_push_api_update_plugin);
    }
    return result;
  }

  Future<Map<String, dynamic>> register(Map<String, dynamic> state) async {
    final scope = sessionScope(state);
    return client.apiPut(
      '$prefix/registrations/${Uri.encodeComponent(state['installation'] as String)}',
      queryParameters: _query(),
      body: {
        'endpoint': state['endpoint'],
        'keys': state['keys'],
        'registration_nonce': state['nonce'],
        'registration_revision': state['revision'],
        'event_kinds': const [
          'turn_done',
          'turn_error',
          'input',
          'input_resolved',
        ],
        if (scope == 'authorized')
          'session_scope': 'authorized'
        else
          'session_ids': state['sessions'],
      },
    );
  }

  Future<Map<String, dynamic>> confirm(
    String installation,
    int generation,
    String challenge,
  ) => client.apiPost(
    '$prefix/registrations/${Uri.encodeComponent(installation)}/confirm',
    queryParameters: _query(),
    body: {'generation': generation, 'challenge': challenge},
  );
  Future<void> revoke(String installation) => client.apiDelete(
    '$prefix/registrations/${Uri.encodeComponent(installation)}',
    queryParameters: _query(),
  );

  Future<Map<String, dynamic>> events(
    String cursor, {
    Map<String, dynamic>? state,
  }) async {
    final authorized = state != null && sessionScope(state) == 'authorized';
    final installation = state?['installation'];
    final generation = state?['generation'];
    int? authority;
    try {
      authority = rust_push.pushEventsAuthorityCode(
        authorized: authorized,
        installationIsString: installation is String,
        generationIsInt: generation is int,
        generation: generation is num ? generation.toDouble() : 0,
      );
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (authority != null
        ? authority == 0
        : authorized &&
              (installation is! String ||
                  generation is! int ||
                  generation <= 0)) {
      throw const FormatException('Invalid push event authority.');
    }
    final response = await client.apiGet(
      '$prefix/events',
      queryParameters: _query({
        'after': cursor,
        'limit': '100',
        if (authorized) ...{
          'installation_id': installation as String,
          'generation': '$generation',
        },
      }),
    );
    // Every page is checked before accepting its first event.
    int? responseCode;
    try {
      responseCode = rust_push.pushEventsResponseCode(
        authorized: authorized,
        installationMatches: response['installation_id'] == installation,
        generationIsInt: response['generation'] is int,
        generationMatches: response['generation'] == generation,
        scopeAuthorized: response['session_scope'] == 'authorized',
      );
    } catch (_) {
      _rustPushFallbackInit();
    }
    if (responseCode != null
        ? responseCode == 0
        : authorized &&
              (response['installation_id'] != installation ||
                  response['generation'] is! int ||
                  response['generation'] != generation ||
                  response['session_scope'] != 'authorized')) {
      throw const FormatException('Push event authority mismatch.');
    }
    return response;
  }
}
