import 'package:uuid/uuid.dart';

import '../../src/rust/api/archive_approval.dart' as rust_archive;
import '../models/connection.dart';

import 'connection_mutation_barrier.dart';
import 'mobile_push_service.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ApprovalAuthorityPlanError extends StateError {
  ApprovalAuthorityPlanError(super.message);
}

T _approvalPlan<T>(T Function() call) {
  try {
    return call();
  } on ApprovalAuthorityPlanError {
    rethrow;
  } catch (err) {
    throw ApprovalAuthorityPlanError('plan failed: $err');
  }
}

/// Client-local provenance, not server authorization. Provenance stores only
/// the application's complete, secret-hashed binding; dispatch owners retain
/// their existing credentials, never copies in payloads or approval metadata.
class NotificationApprovalAuthority {
  NotificationApprovalAuthority._(
    this.connectionId,
    this.accountBinding,
    this.mutation,
    this.owner,
    this._ownerIsCurrent,
    this._refresh,
  );

  static final _process = const Uuid().v4();
  static final _mutations = Expando<String>();
  static final _originPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}:(?:initial|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$',
  );

  static bool _originOk(String mutation) {
    final want = _originPattern.hasMatch(mutation);
    final code = _approvalPlan(
      () => rust_archive.approvalOriginOk(mutation: mutation),
    );
    if (code != (want ? 1 : 0)) {
      throw ApprovalAuthorityPlanError('origin mismatch: $code');
    }
    return want;
  }

  static String _originMutation(String id) {
    final epoch = ConnectionMutationBarrier.capture(id);
    return '$_process:${epoch == null ? 'initial' : (_mutations[epoch] ??= const Uuid().v4())}';
  }

  static Map<String, String> origin(SavedConnection connection) => {
    'approvalAccount': MobilePushService.binding(connection),
    'approvalMutation': _originMutation(connection.id),
  };

  // Only accept the current process/epoch at issuance. At cold consumption an
  // old-process ticket may be adopted only after durable revocation checks.
  static bool isCurrentIssuer(String id, String mutation) =>
      !ConnectionMutationBarrier.isPending(id) &&
      mutation == _originMutation(id);

  static String? adoptWindowsMutation(String id, String mutation) {
    if (ConnectionMutationBarrier.isPending(id) || !_originOk(mutation)) {
      return null;
    }
    final current = _originMutation(id);
    return mutation.startsWith('$_process:') && mutation != current
        ? null
        : current;
  }

  static bool matchesOrigin(
    SavedConnection connection,
    String? account,
    String? mutation,
  ) =>
      !ConnectionMutationBarrier.isPending(connection.id) &&
      account == MobilePushService.binding(connection) &&
      mutation != null &&
      _originOk(mutation) &&
      (!mutation.startsWith('$_process:') ||
          mutation == _originMutation(connection.id));

  static NotificationApprovalAuthority? capture({
    required SavedConnection connection,
    required String? accountBinding,
    required String? originMutation,
    required Object owner,
    required bool Function() ownerIsCurrent,
    required Future<bool> Function() refresh,
  }) {
    final mutation = ConnectionMutationBarrier.capture(connection.id);
    if (!ConnectionMutationBarrier.isCurrent(connection.id, mutation) ||
        !matchesOrigin(connection, accountBinding, originMutation)) {
      return null;
    }
    return NotificationApprovalAuthority._(
      connection.id,
      accountBinding!,
      mutation,
      owner,
      ownerIsCurrent,
      refresh,
    );
  }

  final String connectionId;
  final String accountBinding;
  final Object? mutation;
  final Object owner;
  final bool Function() _ownerIsCurrent;
  final Future<bool> Function() _refresh;

  bool get isCurrent =>
      ConnectionMutationBarrier.isCurrent(connectionId, mutation) &&
      _ownerIsCurrent();

  bool isCurrentFor(SavedConnection connection) =>
      isCurrent &&
      connection.id == connectionId &&
      MobilePushService.binding(connection) == accountBinding;

  Future<bool> validate() async => isCurrent && await _refresh() && isCurrent;

  bool sameCapture(NotificationApprovalAuthority other) =>
      connectionId == other.connectionId &&
      accountBinding == other.accountBinding &&
      identical(mutation, other.mutation) &&
      identical(owner, other.owner);
}
