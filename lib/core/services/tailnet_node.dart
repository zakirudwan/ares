import '../models/connection.dart';
import 'tailnet_native.dart';
import 'tailnet_settings.dart';
import 'tailnet_transport.dart';
import 'tls_client_factory.dart';
import '../../src/rust/api/toast_tailnet_node.dart' as rust_tt;

/// Rust-only fail-loud: native failure/decline is a contract breach.
class TailnetPlanError extends StateError {
  TailnetPlanError(super.message);
}

/// Process-wide embedded-node lifecycle. No global socket or proxy is installed.
/// Callers must explicitly inject [tlsClientFactoryFor] into saved-connection
/// REST and WebSocket clients; normal connections never consult this service.
final class TailnetNodeService {
  TailnetNodeService({
    required this._backend,
    required TailnetSettingsStore settingsStore,
    required String stateDirectory,
  }) : _settings = settingsStore,
       _stateDirectory = stateDirectory {
    bool stateDirBlank() {
      try {
        final code = rust_tt.tailnetStateDirCode(directory: stateDirectory);
        if (code < 0) return stateDirectory.trim().isEmpty;
        return code == 0;
      } catch (e) {
        throw TailnetPlanError('native failure: $e');
      }
    }

    if (stateDirBlank()) {
      throw ArgumentError.value(
        stateDirectory,
        'stateDirectory',
        'Use Android noBackupFilesDir for tsnet node keys',
      );
    }
  }

  final TailnetNodeBackend _backend;
  final TailnetSettingsStore _settings;
  final String _stateDirectory;

  TailnetNodeStatus _status = const TailnetNodeStatus(state: 'stopped');
  String? _connectionId;
  String? _startingConnectionId;
  SavedConnection? _activeConnection;
  SavedConnection? _suspendedConnection;
  TailnetDialer? _dialer;
  bool _transitioning = false;
  int _lifecycleGeneration = 0;

  TailnetNodeStatus get status => _status;
  String? get activeConnectionId => _connectionId;
  bool ownsConnection(String connectionId) {
    try {
      return rust_tt.tailnetOwnsCode(
            activeMatches: _connectionId == connectionId,
            startingMatches: _startingConnectionId == connectionId,
          ) ==
          1;
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
  }

  bool isRunningFor(SavedConnection connection) {
    try {
      return rust_tt.tailnetRunningCode(
            idMatches: _connectionId == connection.id,
            hostMatches: _activeConnection?.host == connection.host,
            portMatches: _activeConnection?.port == connection.port,
            hasDialer: _dialer != null,
          ) ==
          1;
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
  }

  Future<TailnetStoredSettings> settingsFor(String connectionId) =>
      _settings.read(connectionId);

  static bool _sameSettings(
    TailnetConnectionSettings a,
    TailnetConnectionSettings b,
  ) {
    try {
      return rust_tt.tailnetSameSettingsCode(
            enabledSame: a.enabled == b.enabled,
            controlSame: a.controlUrl == b.controlUrl,
            hostnameSame: a.hostname == b.hostname,
            ephemeralSame: a.ephemeral == b.ephemeral,
          ) ==
          1;
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
  }

  Future<TailnetNodeStatus> start(SavedConnection connection) async {
    int startGate;
    try {
      startGate = rust_tt.tailnetStartGateCode(
        transitioning: _transitioning,
        hasOwner: _connectionId != null,
        ownerMatches: _connectionId == connection.id,
        hasDialer: _dialer != null,
      );
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
    if (startGate < 0 || startGate > 3) {
      throw TailnetPlanError('decline $startGate');
    }
    if (startGate == 0) {
      throw StateError('An embedded Tailscale lifecycle change is in progress');
    }
    if (startGate == 1) {
      throw StateError(
        'The embedded node is already owned by another connection',
      );
    }
    if (startGate == 2) {
      return _status;
    }
    // Claim the transition before the first await so concurrent callers cannot
    // both enter the native process-wide start boundary.
    _transitioning = true;
    final generation = ++_lifecycleGeneration;
    _startingConnectionId = connection.id;
    _status = const TailnetNodeStatus(state: 'starting');
    try {
      final stored = await _settings.read(connection.id);
      if (generation != _lifecycleGeneration) return _status;
      if (!stored.settings.enabled) {
        _status = const TailnetNodeStatus(state: 'disabled');
        return _status;
      }
      final result = await _backend.start(
        stateDirectory: _stateDirectory,
        authKey: await _settings.authKeyForStart(connection.id) ?? '',
        settings: stored.settings,
      );
      final current = await _settings.read(connection.id);
      bool stale;
      try {
        stale =
            rust_tt.tailnetStaleCode(
              generationMatches: generation == _lifecycleGeneration,
              enabled: current.settings.enabled,
              sameSettings: _sameSettings(current.settings, stored.settings),
            ) ==
            1;
      } catch (e) {
        throw TailnetPlanError('native failure: $e');
      }
      if (stale) {
        // A disable or replacement configuration won while native registration
        // was in flight. Close only that stale native node; never write the old
        // settings or auth key back over the user's newer configuration.
        await _backend.close();
        int staleClose;
        try {
          staleClose = rust_tt.tailnetStaleCloseCode(
            stale: true,
            generationMatches: generation == _lifecycleGeneration,
          );
        } catch (e) {
          throw TailnetPlanError('native failure: $e');
        }
        if (staleClose != 1 && staleClose != 2) {
          throw TailnetPlanError('decline $staleClose');
        }
        if (staleClose == 1) {
          _clearTransport();
          _suspendedConnection = null;
          _status = const TailnetNodeStatus(state: 'disabled');
        }
        return _status;
      }
      final dialer = TailnetDialer.forConnection(
        connection,
        proxyHost: result.proxyHost,
        proxyPort: result.proxyPort,
        proxyUsername: result.proxyUsername,
        proxyPassword: result.proxyPassword,
      );
      _connectionId = connection.id;
      _activeConnection = connection;
      _suspendedConnection = null;
      _dialer = dialer;
      _status = TailnetNodeStatus(
        state: result.status.state,
        tailscaleIps: List<String>.unmodifiable(result.status.tailscaleIps),
      );
      return _status;
    } on TailnetNativeException catch (error) {
      return _startFailed(error.code, generation);
    } on TailnetTransportException catch (error) {
      return _startFailed(error.code, generation);
    } on TailnetPlanError {
      // Plain fence: never leave a native node orphaned or status stuck.
      try {
        await _backend.close();
      } catch (_) {}
      if (generation == _lifecycleGeneration) {
        _clearTransport();
        _status = const TailnetNodeStatus(state: 'error', lastError: 'plan');
      }
      rethrow;
    } catch (_) {
      return _startFailed('start_failed', generation);
    } finally {
      if (generation == _lifecycleGeneration) _startingConnectionId = null;
      _transitioning = false;
    }
  }

  Future<TailnetNodeStatus> _startFailed(String code, int generation) async {
    try {
      await _backend.close();
    } catch (_) {
      // Native close is best-effort during an already failed start.
    } finally {
      if (generation == _lifecycleGeneration) {
        _clearTransport();
        _status = TailnetNodeStatus(state: 'error', lastError: code);
      }
    }
    return _status;
  }

  /// A factory for the active SavedConnection only. An opted-in connection can
  /// never silently fall back to direct networking when its node is unavailable.
  TlsClientFactory tlsClientFactoryFor(SavedConnection connection) {
    bool running;
    try {
      running =
          rust_tt.tailnetRunningCode(
            idMatches: _connectionId == connection.id,
            hostMatches: _activeConnection?.host == connection.host,
            portMatches: _activeConnection?.port == connection.port,
            hasDialer: _dialer != null,
          ) ==
          1;
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
    if (!running) {
      throw StateError('The embedded Tailscale node is not running');
    }
    return TlsClientFactory(tailnetDialer: _dialer);
  }

  Future<TailnetNodeStatus> refreshStatus() async {
    try {
      final next = await _backend.status();
      _status = TailnetNodeStatus(
        state: next.state,
        tailscaleIps: List<String>.unmodifiable(next.tailscaleIps),
      );
      return _status;
    } on TailnetNativeException catch (error) {
      _status = TailnetNodeStatus(state: 'error', lastError: error.code);
      return _status;
    }
  }

  Future<void> close() async {
    // Plain fence: cleanup is never plan-gated.
    final invalidateNow = _transitioning;
    _lifecycleGeneration++;
    _startingConnectionId = null;
    if (invalidateNow) {
      // Native start holds its own mutex, so waiting here would make the
      // disable control hang. Invalidate it now; the late start closes itself.
      _clearTransport();
      _suspendedConnection = null;
      _status = const TailnetNodeStatus(state: 'stopped');
      return;
    }
    _transitioning = true;
    try {
      await _backend.close();
      _clearTransport();
      _suspendedConnection = null;
      _status = const TailnetNodeStatus(state: 'stopped');
    } finally {
      _transitioning = false;
    }
  }

  Future<void> suspendForBackground() async {
    final active = _activeConnection;
    if (active == null) return;
    await close();
    _suspendedConnection = active;
  }

  Future<TailnetNodeStatus> resumeFromBackground() async {
    final connection = _suspendedConnection;
    bool resume;
    try {
      final resumeCode = rust_tt.tailnetResumeCode(
        hasSuspended: connection != null,
      );
      if (resumeCode != 0 && resumeCode != 1) {
        throw TailnetPlanError('decline $resumeCode');
      }
      resume = resumeCode == 1;
    } on TailnetPlanError {
      rethrow;
    } catch (e) {
      throw TailnetPlanError('native failure: $e');
    }
    if (!resume) {
      if (connection != null) {
        throw TailnetPlanError('resume declined with suspended connection');
      }
      return _status;
    }
    if (connection == null) {
      throw TailnetPlanError('resume without suspended connection');
    }
    _suspendedConnection = null;
    return start(connection);
  }

  /// Account deletion/import cleanup is local and unconditional even if the
  /// control-plane logout fails. The explicit Forget UI uses [forgetNode]
  /// instead, which retains settings for retry when logout fails.
  Future<void> purgeAccount(String connectionId) async {
    final ownsNode = _connectionId == connectionId;
    try {
      if (ownsNode) {
        await _backend.logout();
      }
    } finally {
      if (ownsNode) {
        _clearTransport();
        _suspendedConnection = null;
        _status = const TailnetNodeStatus(state: 'stopped');
      }
      await _settings.clear(connectionId);
    }
  }

  /// Logs the node out of the tailnet, closes its proxy and erases the selected
  /// connection's auth key and opt-in settings. This is the Forget-node action's
  /// service boundary; UI activation must ask for explicit confirmation first.
  Future<void> forgetNode(String connectionId) async {
    // Plain fence: cleanup gate is never plan-gated.
    final forgetAllowed = !_transitioning;
    if (!forgetAllowed) {
      throw StateError('An embedded Tailscale lifecycle change is in progress');
    }
    _transitioning = true;
    try {
      final ownsNode = _connectionId == connectionId;
      final ownsSuspended = _suspendedConnection?.id == connectionId;
      if (ownsNode) {
        try {
          await _backend.logout();
        } finally {
          _clearTransport();
          _suspendedConnection = null;
        }
      } else if (ownsSuspended) {
        _suspendedConnection = null;
      }
      await _settings.clear(connectionId);
      if (ownsNode) {
        _status = const TailnetNodeStatus(state: 'stopped');
      }
    } finally {
      _transitioning = false;
    }
  }

  void _clearTransport() {
    _connectionId = null;
    _activeConnection = null;
    _dialer = null;
  }
}
