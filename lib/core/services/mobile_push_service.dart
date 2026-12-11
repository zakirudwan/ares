import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../l10n/service_strings.dart';
import '../parked_automotive.dart';
import 'connection_manager.dart';
import 'connection_mutation_barrier.dart';
import 'mobile_push_api.dart';
import 'notification_prefs.dart';
import '../../src/rust/api/mobile_push.dart' as rust_mp;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _mpNativeFailed = false;
void _mpNoteFailure(Object error) {
  if (_mpNativeFailed) return;
  _mpNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _mpNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _mpNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _mpPlan(Object Function() call, int Function() fallback, int max) {
  if (_mpNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _mpNoteFailure(e);
    return fallback();
  }
}

int _mpStateMask(Map<String, dynamic> state, bool hasTap) => _mpPlan(
  () => rust_mp.mpStateMask(
    enabledTrue: state['enabled'] == true,
    activeTrue: state['active'] == true,
    hasTap: hasTap,
    revocations: (state['revocations'] as List? ?? []).length,
  ),
  () =>
      (state['enabled'] == true ? 1 : 0) |
      (state['enabled'] == true && state['active'] == true ? 2 : 0) |
      (hasTap ? 4 : 0) |
      ((state['revocations'] as List? ?? []).isNotEmpty ? 8 : 0),
  15,
);

int _mpKindsMask(NotificationPrefs prefs) => _mpPlan(
  () => rust_mp.mpKindsMask(
    master: prefs.enabled,
    turnDone: prefs.kindEnabled(HermesNotificationKind.turnDone),
    turnError: prefs.kindEnabled(HermesNotificationKind.turnError),
    input: prefs.kindEnabled(HermesNotificationKind.input),
  ),
  () =>
      (prefs.enabled ? 1 : 0) |
      (prefs.kindEnabled(HermesNotificationKind.turnDone) ? 2 : 0) |
      (prefs.kindEnabled(HermesNotificationKind.turnError) ? 4 : 0) |
      (prefs.kindEnabled(HermesNotificationKind.input) ? 8 : 0),
  15,
);

List<String> _mpKinds(int mask) => [
  if (mask & 2 != 0) 'turn_done',
  if (mask & 4 != 0) 'turn_error',
  if (mask & 8 != 0) ...['input', 'input_resolved'],
];

/// A verified event route, not a URL or approval. Recheck [isRouteCurrent] after
/// any asynchronous session lookup, immediately before navigating.
class MobilePushRoute {
  const MobilePushRoute(
    this.connection,
    this.sessionId,
    this.eventId,
    this.authority,
  );
  final SavedConnection connection;
  final String sessionId;
  final String eventId;
  final Map<String, dynamic> authority;
}

/// A read-only diagnosis, owned by its caller rather than shared consent state.
class MobilePushAvailability {
  const MobilePushAvailability._(this.status, this.error);
  final String status;
  final String? error;
}

/// Optional, one explicitly selected saved connection per Android installation.
/// Native encrypted storage is the source of truth. Startup never requests
/// permission, registers a distributor, or blocks credential hydration.
class MobilePushService extends ChangeNotifier with WidgetsBindingObserver {
  MobilePushService({
    MethodChannel? channel,
    DashboardClient Function(SavedConnection)? clientFactory,
    bool? supported,
    AppLocalizations? strings,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _clientFactory = clientFactory ?? _dashboard,
       _providedStrings = strings,
       supported =
           !isParkedAutomotive &&
           (supported ??
               (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) {
    status = _strings.off;
  }
  static const channelName = 'com.hermesagent.hermes_android/mobile_push';
  static final shared = MobilePushService();
  final MethodChannel _channel;
  final DashboardClient Function(SavedConnection) _clientFactory;
  final AppLocalizations? _providedStrings;
  AppLocalizations get _strings => _providedStrings ?? serviceStrings;
  final bool supported;
  ConnectionManager? _manager;
  Future<void>? _initialization;
  Map<String, dynamic> _state = {};
  Map<String, dynamic>? _tap;
  Future<void>? _flight;
  bool _dirty = false;
  bool _closed = false;
  int _epoch = 0;
  String? _enablingConnection;
  bool get enabling => _enablingConnection != null;
  String get pendingConnectionId => _enablingConnection ?? '';
  late String status;
  String? error;
  List<Map<String, dynamic>> events = [];
  String get connectionId => _state['connection'] as String? ?? '';
  bool get enabled => _mpStateMask(_state, _tap != null) & 1 != 0;
  bool get active => _mpStateMask(_state, _tap != null) & 2 != 0;
  String get sessionScope => _state['session_scope'] as String? ?? 'explicit';
  List<String> get sessionIds =>
      List<String>.from(_state['sessions'] as List? ?? []);
  bool get hasPendingTap => _mpStateMask(_state, _tap != null) & 4 != 0;
  int get pendingRevocations => (_state['revocations'] as List? ?? []).length;

  static DashboardClient _dashboard(SavedConnection c) =>
      DashboardClient.fromConnection(c);
  static String binding(SavedConnection c) => sha256
      .convert(
        utf8.encode(
          jsonEncode({
            ...c.toMap(),
            'api_key': c.apiKey,
            'dashboard_password': c.dashboardPassword,
            if (c.clientCertificate != null)
              'client_key_password': c.clientCertificate!.privateKeyPassword,
          }),
        ),
      )
      .toString();
  SavedConnection? _connection(String id) =>
      _manager?.getConnections().where((c) => c.id == id).firstOrNull;

  Future<bool> _refreshCredentialCache(String id) async {
    final manager = _manager;
    final mutation = ConnectionMutationBarrier.capture(id);
    final pre = _mpPlan(
      () => rust_mp.mpCredPre(
        mutationCurrent: ConnectionMutationBarrier.isCurrent(id, mutation),
      ),
      () => ConnectionMutationBarrier.isCurrent(id, mutation) ? 1 : 0,
      1,
    );
    if (pre == 0) return false;
    await manager?.refreshConnectionCredentials(id);
    // Flags recomputed after the await.
    return _mpPlan(
          () => rust_mp.mpCredGate(
            closed: _closed,
            sameManager: identical(manager, _manager),
            mutationCurrent: ConnectionMutationBarrier.isCurrent(id, mutation),
          ),
          () =>
              !_closed &&
                  identical(manager, _manager) &&
                  ConnectionMutationBarrier.isCurrent(id, mutation)
              ? 1
              : 0,
          1,
        ) ==
        1;
  }

  Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, dynamic>? args,
  ]) async => Map<String, dynamic>.from(
    await _channel.invokeMapMethod<String, dynamic>(method, args) ?? {},
  );

  Future<void> initialize(ConnectionManager manager) {
    _manager = manager;
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    if (_mpPlan(
          () => rust_mp.mpInitPlan(supported: supported, closed: _closed),
          () => !supported ? 0 : (_closed ? 1 : 2),
          2,
        ) ==
        0) {
      status = _strings.rel_svc_push_status_android_only;
      return;
    }
    // Do not briefly overwrite a persisted disabled native preference with
    // Dart's startup defaults while the root's preference hydration is pending.
    await NotificationPrefsStore.load();
    if (_mpPlan(
          () => rust_mp.mpInitPlan(supported: supported, closed: _closed),
          () => !supported ? 0 : (_closed ? 1 : 2),
          2,
        ) ==
        1) {
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') await refresh();
    });
    notificationPrefs.addListener(_preferencesChanged);
    await syncPreferences(notificationPrefs.value);
    await refresh();
  }

  void _preferencesChanged() {
    unawaited(syncPreferences(notificationPrefs.value));
  }

  /// Explicit parity hook for the app's current master/per-kind preferences.
  /// Await this when settings change so headless delivery uses the same policy.
  /// Consent is separately revoked immediately by [disable], not by a toggle
  /// that only suppresses local notifications.
  Future<void> syncPreferences(NotificationPrefs prefs) async {
    if (_mpPlan(
          () => rust_mp.mpSyncGate(supported: supported, closed: _closed),
          () => supported && !_closed ? 1 : 0,
          1,
        ) ==
        0) {
      return;
    }
    try {
      final mask = _mpKindsMask(prefs);
      await _call('preferences', {
        'master': mask & 1 != 0,
        'kinds': _mpKinds(mask),
      });
    } catch (_) {
      error = _strings.rel_svc_push_native_prefs_sync_failed;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_mpPlan(
          () =>
              rust_mp.mpLifecycle(resumed: state == AppLifecycleState.resumed),
          () => state == AppLifecycleState.resumed ? 1 : 0,
          1,
        ) ==
        1) {
      unawaited(refresh());
    }
  }

  Future<List<String>> distributors() async {
    if (_mpPlan(
          () => rust_mp.mpSyncGate(supported: supported, closed: false),
          () => supported ? 1 : 0,
          1,
        ) ==
        0) {
      return [];
    }
    return List<String>.from(
      await _channel.invokeListMethod<String>('distributors') ?? [],
    );
  }

  Future<List<Map<String, dynamic>>> transportOptions() async {
    if (_mpPlan(
          () => rust_mp.mpSyncGate(supported: supported, closed: false),
          () => supported ? 1 : 0,
          1,
        ) ==
        0) {
      return [];
    }
    final options =
        await _channel.invokeListMethod<dynamic>('transportOptions') ?? [];
    return options
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  /// Explicit consent to the server's continuously authorized sessions. Never
  /// broadens persisted legacy allowlists or enrolls on startup.
  Future<void> enableAutomatic(
    SavedConnection connection, {
    String? distributor,
  }) => _enable(connection, distributor ?? 'automatic', const [], 'authorized');

  Future<void> enable(
    SavedConnection connection,
    String distributor,
    List<String> sessions,
  ) async {
    final List<String> ids;
    try {
      ids = MobilePushApi.validateSessionIds(sessions, localizations: _strings);
    } on StateError catch (e) {
      // The settings surface reads this safe, local validation message rather
      // than exposing platform/server exception bodies that may contain secrets.
      error = e.message;
      if (_mpPlan(
            () => rust_mp.mpEnableValidate(closed: _closed),
            () => !_closed ? 1 : 0,
            1,
          ) ==
          1) {
        notifyListeners();
      }
      rethrow;
    }
    return _enable(connection, distributor, ids, 'explicit');
  }

  Future<void> _enable(
    SavedConnection connection,
    String distributor,
    List<String> ids,
    String scope,
  ) async {
    if (_mpPlan(
          () => rust_mp.mpEnableGate(
            supported: supported,
            hasManager: _manager != null,
          ),
          () => supported && _manager != null ? 1 : 0,
          1,
        ) ==
        0) {
      throw StateError(_strings.rel_svc_push_choose_android_connection);
    }
    // Epoch and fingerprint are taken before the closed gate, as before.
    final epoch = ++_epoch;
    final mutationEpoch = ConnectionMutationBarrier.capture(connection.id);
    final fingerprint = binding(connection);
    bool current() {
      final conn = _connection(connection.id);
      return _mpPlan(
            () => rust_mp.mpEnableCurrent(
              closed: _closed,
              epochEq: epoch == _epoch,
              mutationCurrent: ConnectionMutationBarrier.isCurrent(
                connection.id,
                mutationEpoch,
              ),
              hasConn: conn != null,
              bindingEq: conn != null && binding(conn) == fingerprint,
            ),
            () =>
                !_closed &&
                    epoch == _epoch &&
                    ConnectionMutationBarrier.isCurrent(
                      connection.id,
                      mutationEpoch,
                    ) &&
                    _connection(connection.id) != null &&
                    binding(_connection(connection.id)!) == fingerprint
                ? 1
                : 0,
            1,
          ) ==
          1;
    }

    // A new opt-in started during an edit must not queue old consent to run
    // after that edit, even if the saved metadata still looks unchanged.
    if (_mpPlan(
          () => rust_mp.mpEnableStart(
            closed: _closed,
            mutationCurrent: ConnectionMutationBarrier.isCurrent(
              connection.id,
              mutationEpoch,
            ),
          ),
          () =>
              !_closed &&
                  ConnectionMutationBarrier.isCurrent(
                    connection.id,
                    mutationEpoch,
                  )
              ? 1
              : 0,
          1,
        ) ==
        0) {
      return;
    }
    _enablingConnection = connection.id;
    final client = _clientFactory(connection);
    error = null;
    status = _strings.rel_svc_push_status_checking_authorization;
    notifyListeners();
    try {
      if (!await _refreshCredentialCache(connection.id) || !current()) return;
      await _manager!.finishPendingMobilePushChanges();
      if (!current()) return;
      final ticket = await _call('connectionFence', {
        'connection': connection.id,
      });
      // A replacement engine may hydrate before abandoned native writes drain.
      // This ticket is unavailable until the engine-owned drain completes. Now
      // refresh metadata/secrets without waiting behind an unrelated live list
      // owner. A subsequent BEGIN still invalidates this exact enable ticket.
      await _manager!.refreshMobilePushBinding(connection.id);
      if (!current()) return;
      final caps = await MobilePushApi(
        client,
        localizations: _strings,
      ).capabilities(authorized: scope == 'authorized');
      if (!current()) return;
      final permission =
          await _channel.invokeMethod<bool>('permission') == true;
      if (!current()) return;
      if (!permission) {
        throw StateError(
          'Allow Android notifications before enabling mobile push.',
        );
      }
      final prefs = notificationPrefs.value;
      final kindsMask = _mpKindsMask(prefs);
      final state = await _call('enable', {
        'connection_fence': ticket['connection_fence'],
        'connection': connection.id,
        'connection_metadata': _manager!.mobilePushConsentMetadata(
          connection.id,
        ),
        'binding': fingerprint,
        'distributor': distributor,
        'sessions': ids,
        'session_scope': scope,
        'vapid': caps['vapid_public_key'],
        'master': kindsMask & 1 != 0,
        'kinds': _mpKinds(kindsMask),
      });
      if (!current()) return;
      _state = state;
    } catch (e) {
      final currentBefore = current();
      if (currentBefore) {
        // A connector error can occur after native consent was durably stored.
        // Reflect that authority so Disable is still visible and effective.
        try {
          final live = await _call('snapshot');
          final currentAfter = current();
          if (_mpPlan(
                () => rust_mp.mpEnableCatch(
                  currentBefore: currentBefore,
                  currentAfter: currentAfter,
                ),
                () => currentBefore && currentAfter ? 1 : 0,
                1,
              ) ==
              1) {
            _state = live;
          }
        } catch (_) {
          /* preserve original, non-secret error below */
        }
      }
      if (current()) {
        status = _strings.release_core_cloud_status_error;
        error = _message(e, _strings);
        notifyListeners();
      }
      rethrow;
    } finally {
      client.close();
      final fin = _mpPlan(
        () =>
            rust_mp.mpEnableFinally(epochEq: epoch == _epoch, closed: _closed),
        () => epoch != _epoch ? 0 : (_closed ? 1 : 3),
        3,
      );
      if (fin & 1 != 0) {
        _enablingConnection = null;
        if (fin & 2 != 0) notifyListeners();
      }
    }
    if (current()) await refresh();
  }

  /// Invalidates in-flight Dart callbacks synchronously; native consent, queued
  /// hints and notifications are revoked before attempting authenticated DELETE.
  Future<void> disable() async {
    ++_epoch;
    _enablingConnection = null;
    _tap = null;
    events = [];
    status = _strings.off;
    error = null;
    notifyListeners();
    if (_mpPlan(
          () => rust_mp.mpDisableGate(supported: supported, closed: _closed),
          () => supported && !_closed ? 1 : 0,
          1,
        ) ==
        0) {
      return;
    }
    try {
      _state = await _call('disable');
    } catch (_) {
      error = _strings.rel_svc_push_revoke_persist_failed;
      notifyListeners();
      rethrow;
    }
    await refresh();
  }

  /// Read-only server check while off: never requests permission or registers.
  /// Results must be fenced by the caller's lifetime/operation/connection. They
  /// never change shared consent status/errors or invalidate its epoch.
  Future<MobilePushAvailability?> checkAvailability(
    SavedConnection connection,
  ) async {
    if (_mpPlan(
          () => rust_mp.mpAvailabilityGate(
            supported: supported,
            closed: _closed,
            enabled: enabled,
            enabling: enabling,
          ),
          () => supported && !_closed && !enabled && !enabling ? 1 : 0,
          1,
        ) ==
        0) {
      return null;
    }
    final epoch = _epoch;
    final fingerprint = binding(connection);
    final mutation = ConnectionMutationBarrier.capture(connection.id);
    bool current() {
      final conn = _connection(connection.id);
      return _mpPlan(
            () => rust_mp.mpAvailabilityCurrent(
              closed: _closed,
              epochEq: epoch == _epoch,
              enabled: enabled,
              enabling: enabling,
              mutationCurrent: ConnectionMutationBarrier.isCurrent(
                connection.id,
                mutation,
              ),
              hasConn: conn != null,
              bindingEq: conn != null && binding(conn) == fingerprint,
            ),
            () =>
                !_closed &&
                    epoch == _epoch &&
                    !enabled &&
                    !enabling &&
                    ConnectionMutationBarrier.isCurrent(
                      connection.id,
                      mutation,
                    ) &&
                    _connection(connection.id) != null &&
                    binding(_connection(connection.id)!) == fingerprint
                ? 1
                : 0,
            1,
          ) ==
          1;
    }

    final client = _clientFactory(connection);
    try {
      if (!await _refreshCredentialCache(connection.id) || !current()) {
        return null;
      }
      await MobilePushApi(
        client,
        localizations: _strings,
      ).capabilities(authorized: true);
      return current()
          ? MobilePushAvailability._(
              _strings.rel_svc_push_status_off_api_ready,
              null,
            )
          : null;
    } catch (e) {
      return current()
          ? MobilePushAvailability._(
              _strings.release_core_cloud_status_error,
              _message(e, _strings),
            )
          : null;
    } finally {
      client.close();
    }
  }

  Future<void> retry() async {
    final retryPlan = _mpPlan(
      () => rust_mp.mpRetryPlan(
        supported: supported,
        closed: _closed,
        enabled: enabled,
        endpointNull: _state['endpoint'] == null,
        hasError: _state['error'] != null,
      ),
      () => !supported || _closed
          ? 0
          : (enabled && (_state['endpoint'] == null || _state['error'] != null)
                ? 2
                : 1),
      2,
    );
    if (retryPlan == 0) return;
    final epoch = _epoch;
    try {
      if (retryPlan == 2) {
        await _call('retryDistributor');
      }
      await refresh();
    } catch (e) {
      if (_mpPlan(
            () =>
                rust_mp.mpEpochGate(closed: _closed, epochEq: epoch == _epoch),
            () => !_closed && epoch == _epoch ? 1 : 0,
            1,
          ) ==
          1) {
        error = _message(e, _strings);
        status = _strings.release_core_cloud_status_error;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Single flight with a dirty tail: a challenge arriving during PUT is not
  /// lost, and disable/renewal invalidates every subsequent async continuation.
  Future<void> refresh() {
    if (_mpPlan(
          () => rust_mp.mpRefreshGate(
            supported: supported,
            closed: _closed,
            hasFlight: _flight != null,
          ),
          () => !supported || _closed ? 0 : (_flight != null ? 1 : 2),
          2,
        ) ==
        0) {
      return Future.value();
    }
    // Dirty is set before the flight check, as before.
    _dirty = true;
    if (_mpPlan(
          () => rust_mp.mpRefreshGate(
            supported: supported,
            closed: _closed,
            hasFlight: _flight != null,
          ),
          () => !supported || _closed ? 0 : (_flight != null ? 1 : 2),
          2,
        ) ==
        1) {
      return _flight!;
    }
    final flight = _drain();
    _flight = flight;
    flight.whenComplete(() {
      if (identical(_flight, flight)) _flight = null;
      if (_mpPlan(
            () => rust_mp.mpDrainLoop(dirty: _dirty, closed: _closed),
            () => _dirty && !_closed ? 1 : 0,
            1,
          ) ==
          1) {
        unawaited(refresh());
      }
    }).ignore();
    return flight;
  }

  Future<void> _drain() async {
    while (_mpPlan(
          () => rust_mp.mpDrainLoop(dirty: _dirty, closed: _closed),
          () => _dirty && !_closed ? 1 : 0,
          1,
        ) ==
        1) {
      _dirty = false;
      final epoch = _epoch;
      try {
        await _refresh();
      } catch (e) {
        // An uncertain handshake is journalled natively. Do not let callbacks
        // queued by its challenge cause a tight rotate/PUT/fail loop. A later
        // foreground/manual refresh recovers it; a newer consent epoch still
        // gets its queued pass (e.g. disable while the old request failed).
        final pre = _mpPlan(
          () => rust_mp.mpDrainCatchPre(
            epochEq: epoch == _epoch,
            dirty: _dirty,
            closed: _closed,
          ),
          () => epoch != _epoch ? 0 : (_dirty && !_closed ? 1 : 2),
          2,
        );
        if (pre == 0) continue;
        if (pre == 1) {
          var snapshotThrew = false;
          Map<String, dynamic>? live;
          try {
            live = await _call('snapshot');
          } catch (_) {
            // Snapshot throw is suppressed, as before.
            snapshotThrew = true;
          }
          // Do hand off to a newer native authority (endpoint renewal or
          // revocation), rather than suppressing its queued foreground pass.
          final post = _mpPlan(
            () => rust_mp.mpDrainCatch(
              epochEq: epoch == _epoch,
              nonceEq: live != null && live['nonce'] == _state['nonce'],
              revisionEq:
                  live != null && live['revision'] == _state['revision'],
              enabledEq: live != null && live['enabled'] == _state['enabled'],
              snapshotThrew: snapshotThrew,
            ),
            () =>
                epoch != _epoch ||
                    (!snapshotThrew &&
                        (live!['nonce'] != _state['nonce'] ||
                            live['revision'] != _state['revision'] ||
                            live['enabled'] != _state['enabled']))
                ? 0
                : 1,
            1,
          );
          if (post == 0) continue;
        }
        _dirty = false;
        if (_mpPlan(
              () => rust_mp.mpEpochGate(
                closed: _closed,
                epochEq: epoch == _epoch,
              ),
              () => !_closed && epoch == _epoch ? 1 : 0,
              1,
            ) ==
            1) {
          error = _message(e, _strings);
          status = _strings.release_core_cloud_status_error;
          notifyListeners();
        }
      }
    }
  }

  Future<bool> _current(Map<String, dynamic> expected, int epoch) async {
    bool stage() =>
        _mpPlan(
          () =>
              rust_mp.mpCurrentStage(closed: _closed, epochEq: epoch == _epoch),
          () => !_closed && epoch == _epoch ? 1 : 0,
          1,
        ) ==
        1;
    if (!stage()) return false;
    final live = await _call('snapshot');
    if (!stage()) return false;
    final credOk = await _refreshCredentialCache(
      expected['connection'] as String? ?? '',
    );
    // Flags recomputed after awaits; scope check guarded by enabled, as
    // before, and equality flags guarded by the connection lookup.
    final liveEnabled = live['enabled'] == true;
    var scopeOk = false;
    if (liveEnabled) {
      try {
        MobilePushApi.sessionScope(live);
        scopeOk = true;
      } on FormatException {
        scopeOk = false;
      }
    }
    final c = _connection(expected['connection'] as String? ?? '');
    return _mpPlan(
          () => rust_mp.mpCurrentFinal(
            closed: _closed,
            epochEq: epoch == _epoch,
            credOk: credOk,
            liveEnabled: liveEnabled,
            scopeOk: scopeOk,
            hasConn: c != null,
            pendingMutation:
                c != null && ConnectionMutationBarrier.isPending(c.id),
            bindingEq: c != null && binding(c) == expected['binding'],
            installationEq: live['installation'] == expected['installation'],
            nonceEq: live['nonce'] == expected['nonce'],
            generationEq: live['generation'] == expected['generation'],
            scopeEq:
                (live['session_scope'] ?? 'explicit') ==
                (expected['session_scope'] ?? 'explicit'),
            revisionEq: live['revision'] == expected['revision'],
          ),
          () =>
              !_closed &&
                  epoch == _epoch &&
                  credOk &&
                  liveEnabled &&
                  scopeOk &&
                  c != null &&
                  !ConnectionMutationBarrier.isPending(c.id) &&
                  binding(c) == expected['binding'] &&
                  live['installation'] == expected['installation'] &&
                  live['nonce'] == expected['nonce'] &&
                  live['generation'] == expected['generation'] &&
                  (live['session_scope'] ?? 'explicit') ==
                      (expected['session_scope'] ?? 'explicit') &&
                  live['revision'] == expected['revision']
              ? 1
              : 0,
          1,
        ) ==
        1;
  }

  Future<void> _refresh() async {
    final epoch = _epoch;
    final snapshot = await _call('snapshot');
    if (_mpPlan(
          () => rust_mp.mpEpochGate(closed: _closed, epochEq: epoch == _epoch),
          () => !_closed && epoch == _epoch ? 1 : 0,
          1,
        ) ==
        0) {
      return;
    }
    _state = snapshot;
    // Retry recorded failed revokes, but never against changed credentials or a
    // different origin/profile. Such records remain visibly pending.
    for (final raw in snapshot['revocations'] as List? ?? []) {
      final item = Map<String, dynamic>.from(raw as Map);
      final credOk = await _refreshCredentialCache(
        item['connection'] as String,
      );
      // Connection flags only computed when the original would reach them.
      final reachable = credOk && !_closed && epoch == _epoch;
      final c = reachable ? _connection(item['connection'] as String) : null;
      final revPlan = _mpPlan(
        () => rust_mp.mpRevocationPlan(
          credOk: credOk,
          closed: _closed,
          epochEq: epoch == _epoch,
          hasConn: c != null,
          pendingMutation:
              c != null && ConnectionMutationBarrier.isPending(c.id),
          bindingEq: c != null && binding(c) == item['binding'],
        ),
        () => !credOk
            ? 0
            : (_closed || epoch != _epoch
                  ? 1
                  : (c == null ||
                            ConnectionMutationBarrier.isPending(c.id) ||
                            binding(c) != item['binding']
                        ? 0
                        : 2)),
        2,
      );
      if (revPlan == 0) continue;
      if (revPlan == 1) return;
      final client = _clientFactory(c!);
      try {
        await MobilePushApi(client).revoke(item['installation'] as String);
        if (_mpPlan(
              () => rust_mp.mpEpochGate(
                closed: _closed,
                epochEq: epoch == _epoch,
              ),
              () => !_closed && epoch == _epoch ? 1 : 0,
              1,
            ) ==
            0) {
          return;
        }
        final revoked = await _call('revoked', {
          'revokedInstallation': item['installation'],
        });
        if (_mpPlan(
              () => rust_mp.mpEpochGate(
                closed: _closed,
                epochEq: epoch == _epoch,
              ),
              () => !_closed && epoch == _epoch ? 1 : 0,
              1,
            ) ==
            0) {
          return;
        }
        _state = revoked;
      } catch (_) {
        /* durable record retained for next foreground retry */
      } finally {
        client.close();
      }
    }
    final refreshState = _mpPlan(
      () => rust_mp.mpRefreshState(
        enabled: enabled,
        pendingRevocations: pendingRevocations,
      ),
      () => enabled ? 2 : (pendingRevocations > 0 ? 1 : 0),
      2,
    );
    if (refreshState != 2) {
      status = refreshState == 1
          ? _strings.rel_svc_push_status_off_revoke_pending
          : _strings.off;
      notifyListeners();
      return;
    }
    final credOk = await _refreshCredentialCache(connectionId);
    final reachable = credOk && !_closed && epoch == _epoch;
    final connection = reachable ? _connection(connectionId) : null;
    final connPlan = _mpPlan(
      () => rust_mp.mpRefreshConn(
        credOk: credOk,
        closed: _closed,
        epochEq: epoch == _epoch,
        hasConn: connection != null,
        pendingMutation:
            connection != null &&
            ConnectionMutationBarrier.isPending(connection.id),
        bindingEq:
            connection != null && binding(connection) == snapshot['binding'],
      ),
      () => !credOk
          ? 0
          : (_closed || epoch != _epoch
                ? 1
                : (connection != null &&
                          ConnectionMutationBarrier.isPending(connection.id)
                      ? 2
                      : (connection == null ||
                                binding(connection) != snapshot['binding']
                            ? 3
                            : 4))),
      4,
    );
    if (connPlan <= 2) return;
    if (connPlan == 3) {
      // A removed/edited account cannot retain authority from a former login.
      ++_epoch;
      _tap = null;
      _state = await _call('disable');
      status = _strings.rel_svc_push_status_off_connection_changed;
      notifyListeners();
      return;
    }
    final client = _clientFactory(connection!);
    final api = MobilePushApi(client, localizations: _strings);
    var state = snapshot;
    int regStep(int stage) => _mpPlan(
      () => rust_mp.mpRegStep(
        stage: stage,
        hasError: state['error'] != null,
        endpointNull: state['endpoint'] == null,
        activeTrue: state['active'] == true,
        needsRecovery:
            stage == 0 &&
            state['active'] != true &&
            _needsRegistrationRecovery(state),
        generationZero: state['generation'] == 0,
      ),
      () {
        if (stage == 0 && state['error'] != null) return 0;
        if (stage == 0 && state['endpoint'] == null) return 1;
        if (stage == 0 &&
            state['active'] != true &&
            _needsRegistrationRecovery(state)) {
          return 2;
        }
        if (stage <= 1 && state['generation'] == 0) return 3;
        if (stage <= 2 && state['active'] != true) return 4;
        return 5;
      },
      5,
    );
    try {
      MobilePushApi.sessionScope(state);
      final step0 = regStep(0);
      if (step0 == 0) throw StateError(state['error'] as String);
      if (step0 == 1) {
        status = _strings.rel_svc_push_status_pending_endpoint;
        notifyListeners();
        return;
      }
      if (step0 == 2) {
        if (!await _current(state, epoch)) return;
        // Atomic native rotation retains ONLY already-consented account/scope
        // and endpoint keys. It invalidates old proofs/taps before any new PUT.
        state = await _call('recoverRegistration', state);
        if (!await _current(state, epoch)) return;
        _state = state;
        _tap = null;
        events = [];
      }
      if ((step0 == 2 ? regStep(1) : step0) == 3) {
        status = _strings.rel_svc_push_status_registering;
        notifyListeners();
        if (!await _current(state, epoch)) return;
        // The durable native revision travels in this PUT. The server compares
        // it inside its write transaction, not at request/DNS admission, so a
        // superseded pre-commit handler cannot replace a recovered authority.
        // Write-ahead intent must survive process death after server commit but
        // before the response/generation can reach native encrypted storage.
        state = await _call('beginRegistration', state);
        if (!await _current(state, epoch)) return;
        final response = await api.register(state);
        if (!await _current(state, epoch)) return;
        final generation = response['generation'];
        if (_mpPlan(
              () => rust_mp.mpRegisterResp(
                generationIsInt: generation is int,
                generation: generation is int ? generation : 0,
                statusPending: response['status'] == 'pending',
                nonceEq: response['registration_nonce'] == state['nonce'],
                revisionEq:
                    response['registration_revision'] == state['revision'],
              ),
              () =>
                  generation is int &&
                      generation > 0 &&
                      response['status'] == 'pending' &&
                      response['registration_nonce'] == state['nonce'] &&
                      response['registration_revision'] == state['revision']
                  ? 1
                  : 0,
              1,
            ) ==
            0) {
          throw const FormatException('Invalid registration response.');
        }
        state = await _call('generation', {
          ...state,
          'generation': generation as int,
        });
        if (!await _current(state, epoch)) return;
        _state = state;
      }
      if (regStep(2) == 4) {
        final live = await _call('snapshot');
        if (!await _current(state, epoch)) return;
        final challenges = live['challenges'] as List? ?? [];
        for (final raw in challenges) {
          final hint = Map<String, dynamic>.from(raw as Map);
          final expires = hint['expires_at'];
          if (_mpPlan(
                () => rust_mp.mpChallengePlan(
                  generationEq: hint['generation'] == state['generation'],
                  nonceEq: hint['registration_nonce'] == state['nonce'],
                  expiresIsInt: expires is int,
                  expiresLeNow:
                      expires is int &&
                      expires <= DateTime.now().millisecondsSinceEpoch ~/ 1000,
                ),
                () =>
                    hint['generation'] == state['generation'] &&
                        hint['registration_nonce'] == state['nonce'] &&
                        expires is int &&
                        expires > DateTime.now().millisecondsSinceEpoch ~/ 1000
                    ? 1
                    : 0,
                1,
              ) ==
              0) {
            continue;
          }
          state = await _call('beginConfirmation', state);
          if (!await _current(state, epoch)) return;
          final response = await api.confirm(
            state['installation'] as String,
            state['generation'] as int,
            hint['challenge'] as String,
          );
          if (!await _current(state, epoch)) return;
          if (_mpPlan(
                () => rust_mp.mpConfirmResp(
                  statusActive: response['status'] == 'active',
                  generationIsInt: response['generation'] is int,
                  generationEq:
                      response['generation'] is int &&
                      response['generation'] == state['generation'],
                ),
                () =>
                    response['status'] == 'active' &&
                        response['generation'] is int &&
                        response['generation'] == state['generation']
                    ? 1
                    : 0,
                1,
              ) ==
              0) {
            throw const FormatException('Server did not confirm activation.');
          }
          state = await _call('activate', state);
          if (!await _current(state, epoch)) return;
          _state = state;
          break;
        }
      }
      final activeNow = state['active'] == true;
      status = activeNow
          ? _strings.active
          : _strings.rel_svc_push_status_pending_challenge;
      error = null;
      if (activeNow) {
        // Discard old routable data before fetching; a bad later page must not
        // leave a previous authenticated reconciliation usable for stale taps.
        events = [];
        final List<Map<String, dynamic>> reconciled;
        try {
          reconciled = await _events(api, state, epoch);
        } catch (_) {
          _tap = null;
          rethrow;
        }
        if (!await _current(state, epoch)) return;
        events = reconciled;
        final rawTap = await _channel.invokeMapMethod<String, dynamic>(
          'takeTap',
        );
        if (!await _current(state, epoch)) return;
        if (rawTap != null) _tap = Map<String, dynamic>.from(rawTap);
      }
      notifyListeners();
    } finally {
      client.close();
    }
  }

  bool _needsRegistrationRecovery(Map<String, dynamic> state) {
    final attempt =
        state['registration_attempt'] == true ||
        state['confirmation_attempt'] == true;
    final generationZero = state['generation'] == 0;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    var hasLiveProof = false;
    var hasExpired = false;
    // The challenge loop only runs when the original would reach it, so a
    // malformed row throws exactly when it did before. One expired matching
    // challenge forces recovery even beside a live proof.
    if (!attempt && !generationZero) {
      for (final raw in state['challenges'] as List? ?? []) {
        final hint = Map<String, dynamic>.from(raw as Map);
        if (hint['generation'] != state['generation'] ||
            hint['registration_nonce'] != state['nonce'] ||
            hint['expires_at'] is! int) {
          continue;
        }
        if ((hint['expires_at'] as int) <= now) {
          hasExpired = true;
        } else {
          hasLiveProof = true;
        }
      }
    }
    // A proof may never arrive (or native may discard an already-expired one).
    // The local wait ceiling is durable, not a timer reset by every app launch.
    // Migrate pre-journal pending registrations without discarding a usable
    // encrypted proof. No proof and no deadline otherwise means infinite Pending.
    final until = state['pending_until'];
    return _mpPlan(
          () => rust_mp.mpNeedsRecovery(
            attempt: attempt,
            generationZero: generationZero,
            hasExpired: hasExpired,
            hasLiveProof: hasLiveProof,
            pendingUntilIsInt: until is int,
            pendingUntilLeNow: until is int && until <= now,
          ),
          () {
            if (attempt) return 1;
            if (generationZero) return 0;
            if (hasExpired) return 1;
            if (until is int) return until <= now ? 1 : 0;
            return !hasLiveProof ? 1 : 0;
          },
          1,
        ) ==
        1;
  }

  Future<List<Map<String, dynamic>>> _events(
    MobilePushApi api,
    Map<String, dynamic> state,
    int epoch,
  ) async {
    var cursor = '0';
    final result = <String, Map<String, dynamic>>{};
    final visited = <String>{};
    // Cursor paging, never a latest-100 window used as deletion/completion proof.
    for (var page = 0; ; page++) {
      final cursorNew = page < 100 && visited.add(cursor);
      final pagePlan = _mpPlan(
        () => rust_mp.mpEventsPage(page: page, cursorNew: cursorNew),
        () => page >= 100 ? 0 : (!cursorNew ? 1 : 2),
        2,
      );
      if (pagePlan == 0) {
        throw StateError(
          'Event reconciliation incomplete; retry after the server backlog is reduced.',
        );
      }
      if (pagePlan == 1) {
        throw const FormatException('Event cursor did not advance.');
      }
      final response = await api.events(cursor, state: state);
      if (!await _current(state, epoch)) return [];
      final respPlan = _mpPlan(
        () => rust_mp.mpEventsResp(
          eventsIsList: response['events'] is List,
          hasMoreIsBool: response['has_more'] is bool,
          hasMore: response['has_more'] == true,
        ),
        () => response['events'] is! List || response['has_more'] is! bool
            ? 0
            : (response['has_more'] == true ? 2 : 1),
        2,
      );
      if (respPlan == 0) {
        throw const FormatException('Invalid events response.');
      }
      for (final raw in response['events'] as List) {
        if (raw is! Map) continue;
        final event = Map<String, dynamic>.from(raw);
        final explicit = MobilePushApi.sessionScope(state) == 'explicit';
        final expires = event['expires_at'];
        final accept = _mpPlan(
          () => rust_mp.mpEventAccept(
            idValid: MobilePushApi.validIdentifier(
              event['event_id'],
              maxLength: 256,
            ),
            sessionValid: MobilePushApi.validIdentifier(event['session_id']),
            scopeExplicit: explicit,
            sessionInScope:
                explicit &&
                (state['sessions'] as List).contains(event['session_id']),
            kindValid: const [
              'turn_done',
              'turn_error',
              'input',
              'input_resolved',
            ].contains(event['kind']),
            expiresIsNum: expires is num,
            // Expiry double compared in Dart, never converted.
            expiresLeNow:
                expires is num &&
                expires <= DateTime.now().millisecondsSinceEpoch / 1000,
          ),
          () =>
              MobilePushApi.validIdentifier(
                    event['event_id'],
                    maxLength: 256,
                  ) &&
                  MobilePushApi.validIdentifier(event['session_id']) &&
                  (!explicit ||
                      (state['sessions'] as List).contains(
                        event['session_id'],
                      )) &&
                  const [
                    'turn_done',
                    'turn_error',
                    'input',
                    'input_resolved',
                  ].contains(event['kind']) &&
                  expires is num &&
                  expires > DateTime.now().millisecondsSinceEpoch / 1000
              ? 1
              : 0,
          1,
        );
        if (accept == 0) continue;
        result[event['event_id'] as String] = event;
      }
      if (respPlan == 1) return result.values.toList();
      cursor = '${response['next_cursor']}';
    }
  }

  /// Called by root on service changes/resume. Resolves only through the
  /// authenticated event feed; no arbitrary URL, message body, or auto-approval.
  Future<MobilePushRoute?> takePendingNotificationRoute() async {
    final tap = _tap;
    // Tap is nulled before any check, as before.
    _tap = null;
    final state = Map<String, dynamic>.from(_state);
    final epoch = _epoch;
    final tapExpires = tap?['expires_at'];
    final tapPlan = _mpPlan(
      () => rust_mp.mpTapPlan(
        hasTap: tap != null,
        nonceEq: tap != null && tap['nonce'] == state['nonce'],
        revisionEq: tap != null && tap['revision'] == state['revision'],
        generationEq: tap != null && tap['generation'] == state['generation'],
        expiresIsNum: tapExpires is num,
        expiresLeNow:
            tapExpires is num &&
            tapExpires <= DateTime.now().millisecondsSinceEpoch / 1000,
      ),
      () =>
          tap != null &&
              tap['nonce'] == state['nonce'] &&
              tap['revision'] == state['revision'] &&
              tap['generation'] == state['generation'] &&
              tapExpires is num &&
              tapExpires > DateTime.now().millisecondsSinceEpoch / 1000
          ? 1
          : 0,
      1,
    );
    if (tapPlan == 0) return null;
    final currentOk = await _current(state, epoch);
    final event = events
        .where((e) => e['event_id'] == tap!['event_id'])
        .firstOrNull;
    final connection = _connection(state['connection'] as String);
    if (_mpPlan(
          () => rust_mp.mpTapFinal(
            currentOk: currentOk,
            eventFound: event != null,
            hasConn: connection != null,
            prefsEnabled: notificationPrefs.value.enabled,
            kindEnabled: event != null && _kindEnabled(event['kind']),
          ),
          () =>
              currentOk &&
                  event != null &&
                  connection != null &&
                  notificationPrefs.value.enabled &&
                  _kindEnabled(event['kind'])
              ? 1
              : 0,
          1,
        ) ==
        0) {
      return null;
    }
    return MobilePushRoute(
      connection!,
      event!['session_id'] as String,
      event['event_id'] as String,
      {
        for (final key in [
          'connection',
          'binding',
          'installation',
          'nonce',
          'generation',
          'revision',
          'session_scope',
        ])
          key: state[key],
        'route_kind': event['kind'],
        'route_expires_at': event['expires_at'],
      },
    );
  }

  bool _kindEnabled(Object? kind) =>
      _mpPlan(
        () => rust_mp.mpKindEnabled(
          isTurnDone: kind == 'turn_done',
          isTurnError: kind == 'turn_error',
          isInput: kind == 'input' || kind == 'input_resolved',
          turnDoneEnabled: notificationPrefs.value.kindEnabled(
            HermesNotificationKind.turnDone,
          ),
          turnErrorEnabled: notificationPrefs.value.kindEnabled(
            HermesNotificationKind.turnError,
          ),
          inputEnabled: notificationPrefs.value.kindEnabled(
            HermesNotificationKind.input,
          ),
        ),
        () => switch (kind) {
          'turn_done' =>
            notificationPrefs.value.kindEnabled(HermesNotificationKind.turnDone)
                ? 1
                : 0,
          'turn_error' =>
            notificationPrefs.value.kindEnabled(
                  HermesNotificationKind.turnError,
                )
                ? 1
                : 0,
          'input' || 'input_resolved' =>
            notificationPrefs.value.kindEnabled(HermesNotificationKind.input)
                ? 1
                : 0,
          _ => 0,
        },
        1,
      ) ==
      1;
  Future<bool> isRouteCurrent(MobilePushRoute route) async {
    final current = await _current(route.authority, _epoch);
    // Short-circuit preserved: the expiry cast only runs when the earlier
    // flags all hold, exactly as the original && chain.
    final prefsEnabled = current && notificationPrefs.value.enabled;
    final kindEnabled =
        prefsEnabled && _kindEnabled(route.authority['route_kind']);
    final expiresGtNow =
        kindEnabled &&
        (route.authority['route_expires_at'] as num) >
            DateTime.now().millisecondsSinceEpoch / 1000;
    return _mpPlan(
          () => rust_mp.mpRouteCurrent(
            currentOk: current,
            prefsEnabled: notificationPrefs.value.enabled,
            kindEnabled: kindEnabled,
            expiresGtNow: expiresGtNow,
          ),
          () => current && prefsEnabled && kindEnabled && expiresGtNow ? 1 : 0,
          1,
        ) ==
        1;
  }

  static String _message(Object error, AppLocalizations strings) {
    final code = _mpPlan(
      () => rust_mp.mpMessageCode(
        isState: error is StateError,
        msgEq:
            error is StateError &&
            error.message ==
                'Allow Android notifications before enabling mobile push.',
        isFormat: error is FormatException,
        isPlatform: error is PlatformException,
        codeUnavailable:
            error is PlatformException &&
            error.code == 'push_transport_unavailable',
        codeChoice:
            error is PlatformException && error.code == 'push_transport_choice',
        codeMissing:
            error is PlatformException &&
            error.code == 'push_transport_missing',
        isDashboard: error is DashboardHttpException,
        status: error is DashboardHttpException ? error.statusCode : 0,
      ),
      () {
        if (error is StateError &&
            error.message ==
                'Allow Android notifications before enabling mobile push.') {
          return 0;
        }
        if (error is FormatException) return 1;
        if (error is PlatformException) {
          if (error.code == 'push_transport_unavailable') return 2;
          if (error.code == 'push_transport_choice') return 3;
          if (error.code == 'push_transport_missing') return 4;
        }
        if (error is DashboardHttpException) {
          if (error.statusCode == 404) return 5;
          if (error.statusCode == 401 || error.statusCode == 403) return 6;
        }
        return 7;
      },
      7,
    );
    // Never surface server/platform exception bodies (endpoint/auth secrets).
    return switch (code) {
      0 => strings.rel_svc_push_allow_android_notifications_retry,
      1 => strings.rel_svc_push_plugin_invalid,
      2 => strings.rel_svc_push_transport_unavailable,
      3 => strings.rel_svc_push_transport_choice,
      4 => strings.rel_svc_push_transport_missing,
      5 => strings.rel_svc_push_companion_unavailable,
      6 => strings.rel_svc_push_server_denied,
      _ => strings.rel_svc_push_not_ready,
    };
  }

  @override
  void dispose() {
    _closed = true;
    ++_epoch;
    notificationPrefs.removeListener(_preferencesChanged);
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
