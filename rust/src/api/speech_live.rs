//! Hands-free speech and voice-live mode decisions.
//! Dart keeps TTS, transport, objects and originals as fallback.
//! Outcome indices: 0 completed, 1 canceled, 2 unavailable, 3 failed,
//! 4 deadline (Dart enum order).

fn ascii_ws(c: char) -> bool {
    matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
}

/// Install cancel/error handlers: not parked and (web or not Android).
/// platform: TargetPlatform.index (android = 0).
#[flutter_rust_bridge::frb(sync)]
pub fn speech_handlers_code(parked: bool, is_web: bool, platform: i32) -> i32 {
    i32::from(!parked && (is_web || platform != 0))
}

/// prepare() gate: parked or a flight already running blocks.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_prepare_gate(parked: bool, flight: bool) -> i32 {
    i32::from(!parked && !flight)
}

/// Maximum speech input is usable when present and at least 2.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_max_code(present: bool, maximum: i64) -> i32 {
    i32::from(present && maximum >= 2)
}

/// speak() gate: 1 proceed, 0 unavailable, -1 decline (non-ASCII text so
/// Dart Unicode trim stays exact).
#[flutter_rust_bridge::frb(sync)]
pub fn speech_speak_gate(parked: bool, flight: bool, current: bool, text: String) -> i32 {
    if !text.is_ascii() {
        return -1;
    }
    let empty = text.trim_matches(ascii_ws).is_empty();
    i32::from(!(parked || flight || !current || empty))
}

/// Current check: same generation, caller current, not interrupted.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_current_code(generation_eq: bool, current: bool, interrupted_done: bool) -> i32 {
    i32::from(generation_eq && current && !interrupted_done)
}

/// step() outcome: outcome index, or -1 to continue.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_step_code(
    is_outcome: bool,
    outcome: i32,
    current: bool,
    success_code: bool,
    result_is_one: bool,
) -> i32 {
    if is_outcome {
        return outcome;
    }
    if !current {
        return 1;
    }
    if success_code && !result_is_one {
        return 3;
    }
    -1
}

/// Maximum lookup outcome: outcome index, or -1 to proceed to chunks.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_maximum_code(
    is_outcome: bool,
    outcome: i32,
    current: bool,
    is_int: bool,
    maximum: i64,
) -> i32 {
    if is_outcome {
        return outcome;
    }
    if !current {
        return 1;
    }
    if !is_int || maximum < 2 {
        return 2;
    }
    -1
}

/// Native stop confirmed only by result 1.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_stop_code(result_is_one: bool) -> i32 {
    i32::from(result_is_one)
}

/// finally: stop native unless completed (0).
#[flutter_rust_bridge::frb(sync)]
pub fn speech_finally_code(result: i32) -> i32 {
    i32::from(result != 0)
}

/// stop() gate: parked is a no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_stop_gate(parked: bool) -> i32 {
    i32::from(!parked)
}

/// Split speech input exactly like Dart for ASCII text. ["-1"] declines
/// (non-ASCII: UTF-16/surrogate/Unicode \s stay Dart), ["-2"] invalid max.
#[flutter_rust_bridge::frb(sync)]
pub fn speech_split_plan(text: String, maximum: i64) -> Vec<String> {
    if maximum < 2 {
        return vec!["-2".into()];
    }
    if !text.is_ascii() {
        return vec!["-1".into()];
    }
    let max = maximum as usize;
    let bytes = text.as_bytes();
    let mut chunks = Vec::new();
    let mut start = 0usize;
    while start < bytes.len() {
        let mut end = (start + max).min(bytes.len());
        if end < bytes.len() {
            // ASCII: no surrogate adjustment needed.
            let mut space: Option<usize> = None;
            let mut i = end - 1;
            loop {
                if ascii_ws(bytes[i] as char) {
                    space = Some(i);
                    break;
                }
                if i == 0 {
                    break;
                }
                i -= 1;
            }
            if let Some(s) = space {
                if s > start + max / 2 {
                    end = s + 1;
                }
            }
        }
        chunks.push(text[start..end].to_string());
        start = end;
    }
    chunks
}

/// Profile normalize: ["1", trimmed], ["0"] = null, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn live_profile_plan(present: bool, profile: String) -> Vec<String> {
    if !present {
        return vec!["0".into()];
    }
    if !profile.is_ascii() {
        return vec!["-1".into()];
    }
    let t = profile.trim_matches(ascii_ws);
    if t.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), t.to_string()]
    }
}

/// Scope key plan: ["1", key] or ["-1"] decline (non-ASCII profile trim).
#[flutter_rust_bridge::frb(sync)]
pub fn live_scope_plan(connection_id: String, present: bool, profile: String) -> Vec<String> {
    if present && !profile.is_ascii() {
        return vec!["-1".into()];
    }
    let p = if present {
        profile.trim_matches(ascii_ws)
    } else {
        ""
    };
    vec!["1".into(), format!("{connection_id}::{p}")]
}

/// [selected, effective, fellBack, liveAvailable]; mode 0 chained, 1 live.
#[flutter_rust_bridge::frb(sync)]
pub fn live_mode_plan(has_status: bool, is_live: bool, available: bool) -> Vec<i32> {
    let live = has_status && is_live;
    let avail = has_status && available;
    vec![
        i32::from(live),
        i32::from(live && avail),
        i32::from(live && !avail),
        i32::from(avail),
    ]
}

/// Unavailable reason: ["1", trimmed], ["0"] = null, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn live_reason_plan(
    has_status: bool,
    available: bool,
    present: bool,
    reason: String,
) -> Vec<String> {
    if !has_status || available || !present {
        return vec!["0".into()];
    }
    if !reason.is_ascii() {
        return vec!["-1".into()];
    }
    let t = reason.trim_matches(ascii_ws);
    if t.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), t.to_string()]
    }
}

/// refresh(): 0 null (disposed), 1 reuse flight, 2 fetch.
#[flutter_rust_bridge::frb(sync)]
pub fn live_refresh_code(disposed: bool, inflight: bool, key_eq: bool) -> i32 {
    if disposed {
        0
    } else if inflight && key_eq {
        1
    } else {
        2
    }
}

/// Apply fetched status only when alive and flight key still current.
#[flutter_rust_bridge::frb(sync)]
pub fn live_fetch_apply_code(disposed: bool, key_eq: bool) -> i32 {
    i32::from(!disposed && key_eq)
}

/// setMode(): 1 proceed, 0 return current status.
#[flutter_rust_bridge::frb(sync)]
pub fn live_set_mode_code(
    disposed: bool,
    mode: String,
    live_available: bool,
    has_rpc: bool,
) -> i32 {
    if disposed || (mode != "chained" && mode != "gpt-live") {
        return 0;
    }
    if mode == "gpt-live" && !live_available {
        return 0;
    }
    i32::from(has_rpc)
}

/// Account barrier: 1 recapture + clear, 0 ignore.
#[flutter_rust_bridge::frb(sync)]
pub fn live_barrier_code(disposed: bool, is_current: bool) -> i32 {
    i32::from(!disposed && !is_current)
}

/// clearStatus gate.
#[flutter_rust_bridge::frb(sync)]
pub fn live_clear_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// dispose(): remove shared entry only when identical.
#[flutter_rust_bridge::frb(sync)]
pub fn live_dispose_code(shared_identical: bool) -> i32 {
    i32::from(shared_identical)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn speech_decisions() {
        assert_eq!(speech_handlers_code(false, false, 0), 0);
        assert_eq!(speech_handlers_code(false, true, 0), 1);
        assert_eq!(speech_handlers_code(true, true, 2), 0);
        assert_eq!(speech_prepare_gate(false, false), 1);
        assert_eq!(speech_max_code(true, 2), 1);
        assert_eq!(speech_max_code(false, 99), 0);
        assert_eq!(speech_speak_gate(false, false, true, " hi ".into()), 1);
        assert_eq!(speech_speak_gate(false, false, true, " \u{b}".into()), 0);
        assert_eq!(speech_speak_gate(false, false, true, "hé".into()), -1);
        assert_eq!(speech_step_code(false, 0, true, true, false), 3);
        assert_eq!(speech_step_code(false, 0, false, true, true), 1);
        assert_eq!(speech_step_code(true, 4, false, true, false), 4);
        assert_eq!(speech_step_code(false, 0, true, true, true), -1);
        assert_eq!(speech_maximum_code(false, 0, true, true, 1), 2);
        assert_eq!(speech_maximum_code(false, 0, true, true, 5), -1);
        assert_eq!(speech_finally_code(0), 0);
        assert_eq!(speech_finally_code(3), 1);
        assert_eq!(
            speech_split_plan("aaaa bbbb cccc".into(), 6),
            vec!["aaaa ", "bbbb ", "cccc"]
        );
        assert_eq!(speech_split_plan("abcdefgh".into(), 3), vec!["abc", "def", "gh"]);
        assert_eq!(speech_split_plan("héllo world".into(), 4), vec!["-1"]);
        assert_eq!(speech_split_plan("hi".into(), 1), vec!["-2"]);
        assert_eq!(speech_split_plan(String::new(), 4), Vec::<String>::new());
    }

    #[test]
    fn live_decisions() {
        assert_eq!(live_profile_plan(true, " p ".into()), vec!["1", "p"]);
        assert_eq!(live_profile_plan(true, "  ".into()), vec!["0"]);
        assert_eq!(live_profile_plan(false, String::new()), vec!["0"]);
        assert_eq!(live_scope_plan("c".into(), true, " p ".into()), vec!["1", "c::p"]);
        assert_eq!(live_scope_plan("c".into(), false, String::new()), vec!["1", "c::"]);
        assert_eq!(live_mode_plan(true, true, false), vec![1, 0, 1, 0]);
        assert_eq!(live_mode_plan(true, true, true), vec![1, 1, 0, 1]);
        assert_eq!(live_mode_plan(false, false, false), vec![0, 0, 0, 0]);
        assert_eq!(live_reason_plan(true, false, true, " no key ".into()), vec!["1", "no key"]);
        assert_eq!(live_reason_plan(true, true, true, "x".into()), vec!["0"]);
        assert_eq!(live_refresh_code(false, true, true), 1);
        assert_eq!(live_refresh_code(true, true, true), 0);
        assert_eq!(live_set_mode_code(false, "gpt-live".into(), false, true), 0);
        assert_eq!(live_set_mode_code(false, "chained".into(), false, true), 1);
        assert_eq!(live_set_mode_code(false, "bogus".into(), true, true), 0);
        assert_eq!(live_barrier_code(false, false), 1);
    }
}
