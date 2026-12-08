import '../services/gateway_turn_coordinator.dart';
import '../../src/rust/api/gateway_errors.dart' as rust_errors;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustGatewayErrorsInitStarted = false;

void _noteRustGatewayErrorsFailure() {
  if (!_rustGatewayErrorsInitStarted) {
    _rustGatewayErrorsInitStarted = true;
    RustLib.init().catchError((_) {});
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
  if (plan != null) {
    return plan[0] == 1
        ? TurnRecoveryFallback.legacyTransport
        : TurnRecoveryFallback.reportUnavailable;
  }
  if (allowLegacyFallback &&
      error is GatewayTurnCoordinatorException &&
      error.failure == GatewayTurnCoordinatorFailure.unsupportedCapability) {
    return TurnRecoveryFallback.legacyTransport;
  }
  return TurnRecoveryFallback.reportUnavailable;
}

List<int>? _turnRecoveryPlan(Object error, bool allowLegacyFallback) {
  try {
    final unsupported =
        error is GatewayTurnCoordinatorException &&
        error.failure == GatewayTurnCoordinatorFailure.unsupportedCapability;
    final plan = rust_errors.turnRecoveryFallbackPlan(
      allowLegacyFallback: allowLegacyFallback,
      unsupportedCapability: unsupported,
      stockGateway: unsupported && error.stockGateway,
    );
    if (plan.length == 2) return plan;
  } catch (_) {
    _noteRustGatewayErrorsFailure();
  }
  return null;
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
  final plan = _turnRecoveryPlan(error, false);
  if (plan != null) return plan[1] == 1;
  return error is GatewayTurnCoordinatorException &&
      error.failure == GatewayTurnCoordinatorFailure.unsupportedCapability &&
      error.stockGateway;
}
