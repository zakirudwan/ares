import 'package:flutter/foundation.dart';

import '../../src/rust/api/tap_paste.dart' as rust_tap;
import '../models/connection.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class NotificationTapPlanError extends StateError {
  NotificationTapPlanError(super.message);
}

T _tapPlan<T>(T Function() call) {
  try {
    return call();
  } on NotificationTapPlanError {
    rethrow;
  } catch (err) {
    throw NotificationTapPlanError('plan failed: $err');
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
    final want = _dartResolve(
      connectionId: connectionId,
      connections: connections,
      lastConnectionId: lastConnectionId,
    );
    final plan = _tapPlan(
      () => rust_tap.notificationTapPlan(
        connectionId: connectionId,
        ids: [for (final c in connections) c.id],
        lastConnectionId: lastConnectionId,
      ),
    );
    if (plan.length == 1 && plan.single == -1) {
      final plain = [
        connectionId ?? '',
        lastConnectionId ?? '',
        for (final c in connections) c.id,
      ].every((v) => v.codeUnits.every((unit) => unit <= 127));
      if (plain) throw NotificationTapPlanError('tap declined plain input');
      return want;
    }
    final wantCode = switch (want.outcome) {
      NotificationTapOutcome.open => 0,
      NotificationTapOutcome.connectionMissing => 1,
      NotificationTapOutcome.noConnection => 2,
    };
    final wantIndex = want.connection == null
        ? -1
        : connections.indexOf(want.connection!);
    if (plan.length != 2 || plan[0] != wantCode || plan[1] != wantIndex) {
      throw NotificationTapPlanError('tap plan mismatch: $plan');
    }
    return want;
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
