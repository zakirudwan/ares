import '../services/gateway_turn_coordinator.dart';
import '../../src/rust/api/gateway_errors.dart' as rust_errors;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class TurnRecoveryPlanError extends StateError {
  TurnRecoveryPlanError(super.message);
}

T _recoveryPlan<T>(T Function() call) {
  try {
    return call();
  } on TurnRecoveryPlanError {
    rethrow;
  } catch (err) {
    throw TurnRecoveryPlanError('plan failed: $err');
  }
}

/// What the chat surface may do after `recoverPending` failed.
///
/// Recovery failure handling is the last guard against submitting the same
/// prompt twice: an ambiguous failure must never be answered by falling back
/// to the legacy transport, because the durable turn may already exist on the
/// server. Only a gateway that explicitly reports the recovery capability as
/// absent — and reports no pending durable turn — may be answered that way.
enum TurnRecoveryFallback {
  /// The gateway proved it cannot host durable turns and holds none, so the
  /// chat may switch to the clearly-labelled legacy transport.
  legacyTransport,

  /// Everything else: keep the durable transport, surface the error, and keep
  /// the composer blocked rather than risking a duplicate submit.
  reportUnavailable,
}

/// Pure classification of a `recoverPending` failure.
///
/// [allowLegacyFallback] is only true for the first recovery pass of a chat.
/// A later resume that fails must not degrade a gateway that already worked.
TurnRecoveryFallback classifyTurnRecoveryFailure(
  Object error, {
  required bool allowLegacyFallback,
}) {
  final plan = _turnRecoveryPlan(error, allowLegacyFallback);
  return plan[0] == 1
      ? TurnRecoveryFallback.legacyTransport
      : TurnRecoveryFallback.reportUnavailable;
}

List<int> _turnRecoveryPlan(Object error, bool allowLegacyFallback) {
  final unsupported =
      error is GatewayTurnCoordinatorException &&
      error.failure == GatewayTurnCoordinatorFailure.unsupportedCapability;
  final stock = unsupported && error.stockGateway;
  final plan = _recoveryPlan(
    () => rust_errors.turnRecoveryFallbackPlan(
      allowLegacyFallback: allowLegacyFallback,
      unsupportedCapability: unsupported,
      stockGateway: stock,
    ),
  );
  final want = [
    (allowLegacyFallback && unsupported) ? 1 : 0,
    (unsupported && stock) ? 1 : 0,
  ];
  if (plan.length != 2 || plan[0] != want[0] || plan[1] != want[1]) {
    throw TurnRecoveryPlanError('recovery plan mismatch: $plan');
  }
  return plan;
}

/// Whether a legacy-fallback-eligible failure came from a gateway that
/// cleanly does not offer the durable recovery contract (a stock Hermes
/// server), rather than a v2 gateway that broke mid-negotiation.
///
/// The UI uses this to draw an accurate "this server doesn't offer
/// background recovery" notice instead of the failure-toned banner, so a
/// stock-gateway user is not shown a permanent error for a state that is
/// working exactly as designed.
bool turnRecoveryFailureIsStockGateway(Object error) {
  return _turnRecoveryPlan(error, false)[1] == 1;
}
