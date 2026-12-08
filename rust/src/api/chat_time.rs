//! Chat message time plans from `lib/core/models/chat_message_time.dart`.
//!
//! Dart keeps `DateTime`, row maps, and the original logic as
//! fallback. Only the numeric validation/rounding and the source
//! tag classification move to Rust.

/// Dart `ChatMessageTime.recordedTime` plan: epoch milliseconds
/// for valid Unix seconds (fractions preserved), -1 for null.
/// Milliseconds stay below 2^53, so f64 carries them exactly.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_recorded_ms_plan(seconds: f64) -> f64 {
    if !seconds.is_finite() || seconds <= 0.0 || seconds > 253_402_300_799.0 {
        return -1.0;
    }
    (seconds * 1000.0).round()
}

/// Dart `ChatMessageTime.fromRow` source code: 1 sent, 2 received,
/// 0 unknown (null), -1 declines to Dart on non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_time_source_code(source: Option<String>) -> i32 {
    let Some(source) = source else {
        return 0;
    };
    if !source.is_ascii() {
        return -1;
    }
    match source.as_str() {
        "sent" => 1,
        "received" => 2,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recorded_ms_matches_dart() {
        assert_eq!(chat_recorded_ms_plan(1_718_456_700.125), 1_718_456_700_125.0);
        assert_eq!(chat_recorded_ms_plan(0.0), -1.0);
        assert_eq!(chat_recorded_ms_plan(-1.0), -1.0);
        assert_eq!(chat_recorded_ms_plan(f64::NAN), -1.0);
        assert_eq!(chat_recorded_ms_plan(f64::INFINITY), -1.0);
        assert_eq!(chat_recorded_ms_plan(1e100), -1.0);
        assert_eq!(chat_recorded_ms_plan(1_718_456_700_000.0), -1.0);
    }

    #[test]
    fn source_codes_match_dart() {
        assert_eq!(chat_time_source_code(Some("sent".into())), 1);
        assert_eq!(chat_time_source_code(Some("received".into())), 2);
        assert_eq!(chat_time_source_code(Some("recorded".into())), 0);
        assert_eq!(chat_time_source_code(None), 0);
        assert_eq!(chat_time_source_code(Some("sént".into())), -1);
    }
}
