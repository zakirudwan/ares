//! Provider OAuth flow-store and completion-cue decisions, flag/code
//! only. Dart keeps SharedPreferences, JSON maps, audio output, the
//! flow key (connection id + profile), objects and the original
//! implementations as fallback. No token, id or profile enters Rust.

/// Stored-flow expiry: 1 still alive (expires strictly after now),
/// 0 expired, -1 decline non-finite or beyond exact f64 integers.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_flow_expiry_code(expires_ms: f64, now_ms: f64) -> i32 {
    const LIMIT: f64 = 9_007_199_254_740_992.0;
    if !expires_ms.is_finite()
        || !now_ms.is_finite()
        || expires_ms.abs() > LIMIT
        || now_ms.abs() > LIMIT
    {
        return -1;
    }
    i32::from(expires_ms > now_ms)
}

/// Clear decision for a well-formed stored flow: 1 remove, 0 keep
/// because a provider/session filter does not match. Malformed data
/// stays Dart's catch path, which also removes.
#[flutter_rust_bridge::frb(sync)]
pub fn oauth_flow_clear_code(
    has_provider_filter: bool,
    provider_match: bool,
    has_session_filter: bool,
    session_is_map: bool,
    session_match: bool,
) -> i32 {
    if has_provider_filter && !provider_match {
        return 0;
    }
    if has_session_filter && (!session_is_map || !session_match) {
        return 0;
    }
    1
}

/// CompletionTone index for the stored sound choice
/// (WindowsCompletionSound system/mail/reminder/silent = 0/1/2/3),
/// -1 for none: muted or silent. Unknown indices decline as -2.
#[flutter_rust_bridge::frb(sync)]
pub fn cue_tone_index(mute_app_sounds: bool, sound_index: i32) -> i32 {
    if mute_app_sounds {
        return -1;
    }
    match sound_index {
        0 => 0,
        1 => 1,
        2 => 2,
        3 => -1,
        _ => -2,
    }
}

/// App-in-front rule: lifecycle index -1 null, 0 resumed, 1 inactive,
/// 2 paused, 3 detached, 4 hidden. Null/resumed always in front;
/// inactive only off Windows. Unknown indices decline as -1.
#[flutter_rust_bridge::frb(sync)]
pub fn cue_in_front_code(state_index: i32, is_windows: bool) -> i32 {
    match state_index {
        -1 | 0 => 1,
        1 => i32::from(!is_windows),
        2..=4 => 0,
        _ => -1,
    }
}

/// Dedupe decision: 1 play (no recent cue for the key, or the last one
/// is older than the 5 s window), 0 swallow as a duplicate. Ages are
/// monotonic-clock milliseconds; non-finite declines as -1.
#[flutter_rust_bridge::frb(sync)]
pub fn cue_dedupe_code(now_ms: f64, last_ms: Option<f64>) -> i32 {
    if !now_ms.is_finite() {
        return -1;
    }
    match last_ms {
        None => 1,
        Some(last) if !last.is_finite() => -1,
        Some(last) => i32::from(now_ms - last > 5000.0),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oauth_flow_decisions() {
        assert_eq!(oauth_flow_expiry_code(2000.0, 1000.0), 1);
        assert_eq!(oauth_flow_expiry_code(1000.0, 1000.0), 0);
        assert_eq!(oauth_flow_expiry_code(f64::NAN, 0.0), -1);
        assert_eq!(oauth_flow_clear_code(false, false, false, false, false), 1);
        assert_eq!(oauth_flow_clear_code(true, false, false, false, false), 0);
        assert_eq!(oauth_flow_clear_code(false, false, true, false, true), 0);
        assert_eq!(oauth_flow_clear_code(true, true, true, true, true), 1);
    }

    #[test]
    fn cue_decisions() {
        assert_eq!(cue_tone_index(true, 0), -1);
        assert_eq!(cue_tone_index(false, 0), 0);
        assert_eq!(cue_tone_index(false, 3), -1);
        assert_eq!(cue_tone_index(false, 9), -2);
        assert_eq!(cue_in_front_code(-1, true), 1);
        assert_eq!(cue_in_front_code(1, false), 1);
        assert_eq!(cue_in_front_code(1, true), 0);
        assert_eq!(cue_in_front_code(2, false), 0);
        assert_eq!(cue_in_front_code(9, false), -1);
        assert_eq!(cue_dedupe_code(100.0, None), 1);
        assert_eq!(cue_dedupe_code(5100.0, Some(100.0)), 0);
        assert_eq!(cue_dedupe_code(5101.0, Some(100.0)), 1);
        assert_eq!(cue_dedupe_code(f64::INFINITY, None), -1);
    }
}
