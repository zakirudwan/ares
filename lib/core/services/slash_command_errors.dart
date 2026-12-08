// How a slash-command RPC failed, shared by Classic and NextGen so both read
// a gateway refusal and a lost reply the same way.
import 'ws_client.dart';
import '../../src/rust/api/gateway_errors.dart' as rust_errors;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustGatewayErrorsInitStarted = false;

void _noteRustGatewayErrorsFailure() {
  if (!_rustGatewayErrorsInitStarted) {
    _rustGatewayErrorsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}


/// The gateway refused this invocation before running it.
///
/// The exact `unsupported_command` reason is authoritative on every transport
/// (codes 4001 and 4018). A naked 4018 is not enough: the TUI gateway also
/// uses it for quick-command failures and dispatch-required skills. Only the
/// legacy not-a-command forms count without a reason.
bool isSlashCommandRefusal(JsonRpcError error) {
  final plan = _slashErrorPlan(error);
  if (plan != null) return plan[0] == 1;
  return _dartIsSlashCommandRefusal(error);
}

List<int>? _slashErrorPlan(JsonRpcError error) {
  try {
    final plan = rust_errors.slashErrorPlan(
      reason: error.reason,
      hasCode: error.code != null,
      code: error.code ?? 0,
      message: error.message,
    );
    if (plan.length == 2) return plan;
  } catch (_) {
    _noteRustGatewayErrorsFailure();
  }
  return null;
}

bool _dartIsSlashCommandRefusal(JsonRpcError error) =>
    error.reason == 'unsupported_command' ||
    (error.reason == null &&
        error.code == 4018 &&
        (error.message == 'unsupported_command' ||
            error.message.startsWith(
              'not a quick/plugin/bundle/skill command:',
            )));

/// The request may have reached the gateway, but no reply came back: it
/// timed out or the socket dropped after the write. The command may still be
/// running, so the caller must never retry it or send it another way.
bool isSlashDeliveryUnknown(JsonRpcError error) {
  final plan = _slashErrorPlan(error);
  if (plan != null) return plan[1] == 1;
  return error.message == 'Timeout' || error.reason == 'connection_closed';
}
