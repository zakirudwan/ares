//! Error classification plans from
//! `lib/core/services/slash_command_errors.dart` and
//! `lib/core/utils/turn_recovery_fallback.dart`.
//!
//! Exception types stay Dart; Dart extracts plain fields and
//! keeps the original logic as fallback. Non-ASCII message or
//! reason declines (-1) so Dart string semantics win.

fn ascii_only(value: &str) -> bool {
    value.bytes().all(|byte| byte.is_ascii())
}

/// Dart `isSlashCommandRefusal` + `isSlashDeliveryUnknown` plan:
/// [refusal, delivery_unknown] as 0/1, or [-1] decline.
/// `code` is only read when `has_code`.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_error_plan(
    reason: Option<String>,
    has_code: bool,
    code: i32,
    message: String,
) -> Vec<i32> {
    if !ascii_only(&message)
        || reason.as_deref().is_some_and(|value| !ascii_only(value))
    {
        return vec![-1];
    }
    let refusal = reason.as_deref() == Some("unsupported_command")
        || (reason.is_none()
            && has_code
            && code == 4018
            && (message == "unsupported_command"
                || message.starts_with("not a quick/plugin/bundle/skill command:")));
    let delivery_unknown =
        message == "Timeout" || reason.as_deref() == Some("connection_closed");
    vec![i32::from(refusal), i32::from(delivery_unknown)]
}

/// Dart `classifyTurnRecoveryFailure` +
/// `turnRecoveryFailureIsStockGateway` plan:
/// [legacy_transport, stock_gateway] as 0/1. Dart passes whether
/// the error is the coordinator exception with the unsupported
/// capability failure, plus its stock-gateway flag.
#[flutter_rust_bridge::frb(sync)]
pub fn turn_recovery_fallback_plan(
    allow_legacy_fallback: bool,
    unsupported_capability: bool,
    stock_gateway: bool,
) -> Vec<i32> {
    vec![
        i32::from(allow_legacy_fallback && unsupported_capability),
        i32::from(unsupported_capability && stock_gateway),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slash_error_matches_dart() {
        assert_eq!(
            slash_error_plan(Some("unsupported_command".into()), false, 0, "x".into()),
            vec![1, 0]
        );
        assert_eq!(
            slash_error_plan(None, true, 4018, "unsupported_command".into()),
            vec![1, 0]
        );
        assert_eq!(
            slash_error_plan(
                None,
                true,
                4018,
                "not a quick/plugin/bundle/skill command: /x".into()
            ),
            vec![1, 0]
        );
        // A naked 4018 with another message is not a refusal.
        assert_eq!(
            slash_error_plan(None, true, 4018, "boom".into()),
            vec![0, 0]
        );
        assert_eq!(
            slash_error_plan(Some("other".into()), true, 4018, "unsupported_command".into()),
            vec![0, 0]
        );
        assert_eq!(
            slash_error_plan(None, false, 0, "Timeout".into()),
            vec![0, 1]
        );
        assert_eq!(
            slash_error_plan(Some("connection_closed".into()), false, 0, "x".into()),
            vec![0, 1]
        );
        assert_eq!(slash_error_plan(None, false, 0, "é".into()), vec![-1]);
    }

    #[test]
    fn turn_recovery_matches_dart() {
        assert_eq!(turn_recovery_fallback_plan(true, true, true), vec![1, 1]);
        assert_eq!(turn_recovery_fallback_plan(false, true, true), vec![0, 1]);
        assert_eq!(turn_recovery_fallback_plan(true, false, true), vec![0, 0]);
    }
}
