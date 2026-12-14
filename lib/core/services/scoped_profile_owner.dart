import 'package:flutter/foundation.dart';

import '../../src/rust/api/worker_owner.dart' as rust_worker;
import 'connection_manager.dart';
import 'desktop_gateway_client.dart';
import 'remote_workspace.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ScopedProfileOwnerPlanError extends StateError {
  ScopedProfileOwnerPlanError(super.message);
}

T _ownerPlan<T>(T Function() call) {
  try {
    return call();
  } on ScopedProfileOwnerPlanError {
    rethrow;
  } catch (err) {
    throw ScopedProfileOwnerPlanError('plan failed: $err');
  }
}

/// Test seam for widget tests, whose binding blocks the real HTTP client.
/// Production leaves this null and opens a profile-scoped gateway client.
@visibleForTesting
Future<Object?> Function(
  SavedConnection connection,
  String profile,
  Future<Object?> Function(WorkspaceTarget target) action,
)?
debugProfileOwnerBinding;

/// Binds a fresh owner for [profile] on the same saved gateway. The caller's
/// chat profile is left alone, and this client does not reconnect on its own.
Future<T> withProfileOwner<T>(
  SavedConnection connection,
  String profile,
  Future<T> Function(WorkspaceTarget target) action,
) async {
  final hook = debugProfileOwnerBinding;
  if (hook != null) {
    final value = await hook(
      connection,
      profile,
      (target) async => action(target),
    );
    return value as T;
  }
  if (!isProfileId(profile)) {
    throw const WorkspaceException(WorkspaceFailure.invalid);
  }
  final gateway = DesktopGatewayClient.fromConnection(
    connection.copyWith(gatewayProfile: profile),
  );
  gateway.setReconnectAllowed(false);
  final pane = gateway.workspace.pane();
  try {
    final target = await pane.bind(gateway.workspace.route());
    final want = target.isCurrent && target.effectiveProfile == profile;
    final code = _ownerPlan(
      () => rust_worker.profileOwnerMatchCode(
        isCurrent: target.isCurrent,
        hasEffective: target.effectiveProfile != null,
        effective: target.effectiveProfile ?? '',
        profile: profile,
      ),
    );
    if (code != (want ? 1 : 0)) {
      throw ScopedProfileOwnerPlanError('owner mismatch: $code');
    }
    final ownerMatches = want;
    if (!ownerMatches) {
      throw const WorkspaceException(WorkspaceFailure.mismatch);
    }
    return await action(target);
  } finally {
    pane.close();
    gateway.close();
  }
}
