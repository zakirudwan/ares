import 'package:flutter/foundation.dart';

import '../../src/rust/api/tap_paste.dart' as rust_tap;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/connection.dart';

bool _rustTapInitStarted = false;

void _noteRustTapFailure() {
  if (!_rustTapInitStarted) {
    _rustTapInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// What a notification tap's payload resolves to before any navigation.
enum NotificationTapOutcome {
  /// The payload names (or implies) a saved connection: open its chat.
  open,

  /// The payload names a connection that is no longer saved on this device.
  /// Never fall back to another account; tell the user instead.
  connectionMissing,

  /// A legacy payload with no connection, and no unambiguous default.
  noConnection,
}

/// The saved connection a notification tap belongs to.
///
/// Platform-neutral: Android, iOS, macOS, Linux and Windows taps all carry the
/// same `connectionId`/`sessionId` payload, so every shell (Classic and
/// NextGen) resolves the account the same way before routing to the chat.
@immutable
class NotificationTapResolution {
  const NotificationTapResolution._(this.outcome, [this.connection]);

  final NotificationTapOutcome outcome;
  final SavedConnection? connection;

  /// Resolves [connectionId] against [connections].
  ///
  /// An explicit ID must match exactly: a notification from a deleted (or
  /// replaced) account never opens a chat on a different account. Only legacy
  /// payloads without any connection fall back to the last-used connection,
  /// or the only saved one.
  static NotificationTapResolution resolve({
    required String? connectionId,
    required List<SavedConnection> connections,
    String? lastConnectionId,
  }) {
    try {
      final plan = rust_tap.notificationTapPlan(
        connectionId: connectionId,
        ids: [for (final c in connections) c.id],
        lastConnectionId: lastConnectionId,
      );
      if (plan.isNotEmpty && plan[0] >= 0) {
        return switch (plan[0]) {
          0 => NotificationTapResolution._(
            NotificationTapOutcome.open,
            connections[plan[1]],
          ),
          1 => const NotificationTapResolution._(
            NotificationTapOutcome.connectionMissing,
          ),
          _ => const NotificationTapResolution._(
            NotificationTapOutcome.noConnection,
          ),
        };
      }
    } catch (_) {
      _noteRustTapFailure();
    }
    return _dartResolve(
      connectionId: connectionId,
      connections: connections,
      lastConnectionId: lastConnectionId,
    );
  }

  static NotificationTapResolution _dartResolve({
    required String? connectionId,
    required List<SavedConnection> connections,
    String? lastConnectionId,
  }) {
    if (connectionId != null && connectionId.isNotEmpty) {
      final saved = connections
          .where((connection) => connection.id == connectionId)
          .firstOrNull;
      return saved == null
          ? const NotificationTapResolution._(
              NotificationTapOutcome.connectionMissing,
            )
          : NotificationTapResolution._(NotificationTapOutcome.open, saved);
    }
    final preferred = connections
        .where((connection) => connection.id == lastConnectionId)
        .firstOrNull;
    final fallback =
        preferred ?? (connections.length == 1 ? connections.single : null);
    return fallback == null
        ? const NotificationTapResolution._(NotificationTapOutcome.noConnection)
        : NotificationTapResolution._(NotificationTapOutcome.open, fallback);
  }
}
