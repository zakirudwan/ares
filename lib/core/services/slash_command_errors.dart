// How a slash-command RPC failed, shared by Classic and NextGen so both read
// a gateway refusal and a lost reply the same way.
import 'ws_client.dart';
import '../../src/rust/api/gateway_errors.dart' as rust_errors;

/// Rust slash-error plan failed/malformed. Fail-loud, fence at callers.
final class SlashErrorPlanError extends StateError {
  SlashErrorPlanError(super.message);
}

bool _isAscii(String s) => s.codeUnits.every((c) => c < 128);

/// The gateway refused this invocation before running it.
///
/// The exact `unsupported_command` reason is authoritative on every transport
/// (codes 4001 and 4018). A naked 4018 is not enough: the TUI gateway also
/// uses it for quick-command failures and dispatch-required skills. Only the
/// legacy not-a-command forms count without a reason.
bool isSlashCommandRefusal(JsonRpcError error) {
  final plan = _slashErrorPlan(error);
  if (plan == null) return _dartIsSlashCommandRefusal(error);
  return plan[0] == 1;
}

/// Null only on a legitimate decline: non-ASCII message/reason (Dart
/// semantics) or a code that does not fit the FFI i32.
List<int>? _slashErrorPlan(JsonRpcError error) {
  final code = error.code;
  if (code != null && (code < -2147483648 || code > 2147483647)) return null;
  if (!_isAscii(error.message) ||
      (error.reason != null && !_isAscii(error.reason!))) {
    return null;
  }
  final List<int> plan;
  try {
    plan = rust_errors.slashErrorPlan(
      reason: error.reason,
      hasCode: code != null,
      code: code ?? 0,
      message: error.message,
    );
  } catch (_) {
    throw SlashErrorPlanError('slashErrorPlan failed');
  }
  if (plan.length == 1 && plan.first == -1) {
    throw SlashErrorPlanError('slashErrorPlan decline');
  }
  if (plan.length != 2 || plan.any((v) => v != 0 && v != 1)) {
    throw SlashErrorPlanError('slashErrorPlan shape');
  }
  final expected = [
    _dartIsSlashCommandRefusal(error) ? 1 : 0,
    (error.message == 'Timeout' || error.reason == 'connection_closed') ? 1 : 0,
  ];
  if (plan[0] != expected[0] || plan[1] != expected[1]) {
    throw SlashErrorPlanError('slashErrorPlan payload');
  }
  return plan;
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
  if (plan == null) {
    return error.message == 'Timeout' || error.reason == 'connection_closed';
  }
  return plan[1] == 1;
}
