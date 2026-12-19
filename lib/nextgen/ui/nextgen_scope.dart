// What every NextGen screen needs: the shared connection store, preferences,
// the gateway in use and the actions that change it.
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/connection_manager.dart';
import '../../core/services/local_runtime_platform.dart';
import '../../core/widgets/server_profile_sheet.dart';
import '../data/nextgen_gateway.dart';

import '../../src/rust/api/nextgen_scope.dart' as rust_ngsc;

final class NextgenScopePlanError extends StateError {
  NextgenScopePlanError(super.message);
}

int _ngscInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw NextgenScopePlanError('nextgen scope plan native failure: $e');
  }
  if (v < min || v > max) {
    throw NextgenScopePlanError(
      'nextgen scope plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

class NgScope extends InheritedWidget {
  const NgScope({
    super.key,
    required this.connManager,
    required this.gateway,
    required this.connections,
    required this.switchTo,
    required this.addGateway,
    required this.signOut,
    required this.reload,
    required this.signInAgain,
    this.switchServerProfile,
    this.testProfileLoader,
    this.onTurnActivityChanged,
    this.localRuntime,
    this.useLocalConnection,
    this.renameConnection,
    required super.child,
  });

  final ConnectionManager connManager;
  final NextGenGateway gateway;
  final List<SavedConnection> connections;
  final LocalRuntimeController? localRuntime;
  final Future<void> Function(SavedConnection connection)? useLocalConnection;

  /// Switches NextGen to another saved gateway.
  final Future<void> Function(String connectionId) switchTo;

  /// Switches the selected server profile on the active connection in place.
  final Future<void> Function(String? profile)? switchServerProfile;

  /// Optional override for server profile discovery (used by tests).
  final ServerProfileLoader? testProfileLoader;

  /// Recomputes [nextGenTurnActive] across the active gateway and any retained
  /// sibling-profile gateways.
  final VoidCallback? onTurnActivityChanged;

  /// Opens the connect flow to add a gateway.
  final Future<void> Function() addGateway;

  /// Signs out of (and forgets) a gateway.
  final Future<void> Function(SavedConnection connection) signOut;

  /// Re-reads saved connections (after editing them elsewhere).
  final Future<void> Function() reload;

  /// Opens the sign-in flow for the gateway in use.
  final Future<void> Function() signInAgain;

  /// Renames a saved gateway (label only) and refreshes every surface.
  /// Resolves to whether the new name was saved. Null hides Rename.
  final Future<bool> Function(SavedConnection connection, String label)?
  renameConnection;

  SharedPreferences get prefs => connManager.prefs;
  SavedConnection get connection => gateway.connection;

  static NgScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NgScope>();

  static NgScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No NgScope above this widget');
    return scope!;
  }

  @override
  bool updateShouldNotify(NgScope oldWidget) {
    // Short-circuit order gateway -> connections, as the || did: when the
    // gateway changed, connections equality is not evaluated. No other
    // field (connManager, callbacks, localRuntime) ever notifies.
    final gatewayChanged = oldWidget.gateway != gateway;
    if (gatewayChanged) {
      return _ngscInt(
            () => rust_ngsc.ngscUpdateShouldNotifyCode(
              gatewayChanged: true,
              connectionsChanged: false,
            ),
            1,
            1,
          ) ==
          1;
    }
    final connectionsChanged = oldWidget.connections != connections;
    return _ngscInt(
          () => rust_ngsc.ngscUpdateShouldNotifyCode(
            gatewayChanged: false,
            connectionsChanged: connectionsChanged,
          ),
          0,
          1,
        ) ==
        1;
  }
}
