//! NextGen projects scope and read-aloud decisions. Dart keeps objects,
//! channels, secrets, SharedPreferences and originals as fallback. Secret
//! values never enter Rust: only presence booleans and header names.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
}
fn edge_non_ascii(s: &str) -> bool {
    let t = trim_ascii(s);
    t.chars().next().is_some_and(|c| !c.is_ascii())
        || t.chars().last().is_some_and(|c| !c.is_ascii())
}

/// Cache-scope extras (deployment token + sorted custom headers) are hashed
/// only when a token exists or headers are non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_scope_extras_code(has_deployment_token: bool, header_count: i32) -> i32 {
    i32::from(has_deployment_token || header_count > 0)
}

/// Indices sorting header names ascending; [-1] decline on non-ASCII names
/// so Dart UTF-16 compareTo stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_header_order_plan(names: Vec<String>) -> Vec<i32> {
    if names.iter().any(|n| !n.is_ascii()) {
        return vec![-1];
    }
    let mut idx: Vec<i32> = (0..names.len() as i32).collect();
    idx.sort_by(|a, b| names[*a as usize].cmp(&names[*b as usize]));
    idx
}

#[flutter_rust_bridge::frb(sync)]
pub fn projects_connection_id(cache_scope: String) -> String {
    format!("nextgen_{cache_scope}")
}

/// 1 load cached first (support unknown), 0 skip straight to refresh gate.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_load_cached_code(support_unknown: bool) -> i32 {
    i32::from(support_unknown)
}

/// 1 proceed, 0 closed (refresh skipped / call throws in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn projects_open_code(closed: bool) -> i32 {
    i32::from(!closed)
}

/// ["0"] no-op, ["1", spoken] read trimmed text, ["-1"] decline so Dart
/// Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_start_plan(parked: bool, disposed: bool, text: String) -> Vec<String> {
    if parked || disposed {
        return vec!["0".into()];
    }
    if edge_non_ascii(&text) {
        return vec!["-1".into()];
    }
    let spoken = trim_ascii(&text);
    if spoken.is_empty() {
        return vec!["0".into()];
    }
    vec!["1".into(), spoken.into()]
}

/// [speaker kind, owned-direct flag, install side-channel handlers flag].
/// Kind: 0 parked/none, 1 provided, 2 direct, 3 relay, 4 none.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_speaker_plan(
    parked: bool,
    has_speaker: bool,
    has_factory: bool,
    direct_present: bool,
    direct_owned: bool,
    android: bool,
) -> Vec<i32> {
    if parked {
        return vec![0, 0, 0];
    }
    let owned = i32::from(!has_speaker && has_factory && direct_owned);
    let kind = if has_speaker {
        1
    } else if has_factory {
        if direct_present {
            2
        } else {
            4
        }
    } else if android {
        3
    } else {
        4
    };
    let handlers = i32::from(kind == 3 || kind == 4);
    vec![kind, owned, handlers]
}

/// 1 mic may go live, 0 stay hidden.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_monitor_live_code(
    opened: bool,
    ended: bool,
    interrupted: bool,
    disposed: bool,
    intent_current: bool,
) -> i32 {
    i32::from(opened && !ended && !interrupted && !disposed && intent_current)
}

/// Outcome index: 0 completed, 1 canceled, 2 unavailable, 3 failed,
/// 4 deadline. 0 return silently, 1 clear reading, 2 clear + toast.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_finalize_code(
    interrupted: bool,
    outcome_present: bool,
    disposed: bool,
    intent_current: bool,
    outcome: i32,
) -> i32 {
    if interrupted || !outcome_present || disposed || !intent_current {
        return 0;
    }
    if outcome == 0 || outcome == 1 {
        1
    } else {
        2
    }
}

/// [proceed flag, notify flag, stop kind, swallow-next-cancel flag].
/// Stop kind: 0 none (parked), 1 speaker, 2 tts side channel.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_stop_plan(
    parked: bool,
    had_key: bool,
    disposed: bool,
    has_speaker: bool,
) -> Vec<i32> {
    if parked {
        return vec![0, 0, 0, 0];
    }
    vec![
        1,
        i32::from(had_key && !disposed),
        if has_speaker { 1 } else { 2 },
        i32::from(!has_speaker && had_key),
    ]
}

/// 1 claim may proceed after stop, 0 disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_claim_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Speaker path: 0 unavailable (prepare failed), 1 speak now.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_prepared_code(prepared: bool) -> i32 {
    i32::from(prepared)
}

/// TTS path after stop: 0 canceled (stale/disposed), 1 speak now.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_speak_gate_code(disposed: bool, intent_current: bool) -> i32 {
    i32::from(!disposed && intent_current)
}

/// TTS speak result: 1 accepted (side channels own terminal), 0 failed.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_speak_result_code(result_is_one: bool) -> i32 {
    i32::from(result_is_one)
}

/// Side-channel terminal: 0 ignore, 1 swallow one late cancel,
/// 2 clear reading, 3 clear + toast (failed).
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_terminal_code(
    disposed: bool,
    has_reading_key: bool,
    speaking_current: bool,
    outcome: i32,
    swallow_next_cancel: bool,
) -> i32 {
    if disposed || !has_reading_key || !speaking_current {
        return 0;
    }
    if outcome == 1 && swallow_next_cancel {
        return 1;
    }
    if outcome == 3 {
        3
    } else {
        2
    }
}

/// Voice selection: 0 engine default, 1 setLanguage(name), 2 setVoice map.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_voice_code(name_present: bool, name_empty: bool, name_equals_locale: bool) -> i32 {
    if !name_present || name_empty {
        0
    } else if name_equals_locale {
        1
    } else {
        2
    }
}

/// Dispose stopping kind: 0 already done (parked), 1 speaker, 2 tts.
#[flutter_rust_bridge::frb(sync)]
pub fn read_aloud_dispose_code(parked: bool, has_speaker: bool) -> i32 {
    if parked {
        0
    } else if has_speaker {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn projects_decisions() {
        assert_eq!(projects_scope_extras_code(false, 0), 0);
        assert_eq!(projects_scope_extras_code(true, 0), 1);
        assert_eq!(projects_scope_extras_code(false, 2), 1);
        assert_eq!(
            projects_header_order_plan(vec!["b".into(), "a".into(), "a".into()]),
            vec![1, 2, 0]
        );
        assert_eq!(projects_header_order_plan(vec!["é".into()]), vec![-1]);
        assert_eq!(projects_connection_id("abc".into()), "nextgen_abc");
        assert_eq!(projects_load_cached_code(true), 1);
        assert_eq!(projects_open_code(true), 0);
    }

    #[test]
    fn read_aloud_decisions() {
        assert_eq!(
            read_aloud_start_plan(false, false, "  hi  ".into()),
            vec!["1", "hi"]
        );
        assert_eq!(read_aloud_start_plan(false, false, "   ".into()), vec!["0"]);
        assert_eq!(read_aloud_start_plan(true, false, "é".into()), vec!["0"]);
        assert_eq!(read_aloud_start_plan(false, false, " é".into()), vec!["-1"]);
        assert_eq!(
            read_aloud_speaker_plan(false, false, true, true, true, false),
            vec![2, 1, 0]
        );
        assert_eq!(
            read_aloud_speaker_plan(false, false, false, false, false, true),
            vec![3, 0, 1]
        );
        assert_eq!(
            read_aloud_speaker_plan(false, false, false, false, false, false),
            vec![4, 0, 1]
        );
        assert_eq!(
            read_aloud_speaker_plan(true, true, true, true, true, true),
            vec![0, 0, 0]
        );
        assert_eq!(read_aloud_monitor_live_code(true, false, false, false, true), 1);
        assert_eq!(read_aloud_monitor_live_code(true, true, false, false, true), 0);
        assert_eq!(read_aloud_finalize_code(false, true, false, true, 0), 1);
        assert_eq!(read_aloud_finalize_code(false, true, false, true, 3), 2);
        assert_eq!(read_aloud_finalize_code(true, true, false, true, 3), 0);
        assert_eq!(read_aloud_stop_plan(false, true, false, false), vec![1, 1, 2, 1]);
        assert_eq!(read_aloud_stop_plan(true, true, false, true), vec![0, 0, 0, 0]);
        assert_eq!(read_aloud_terminal_code(false, true, true, 1, true), 1);
        assert_eq!(read_aloud_terminal_code(false, true, true, 3, true), 3);
        assert_eq!(read_aloud_terminal_code(false, true, false, 3, false), 0);
        assert_eq!(read_aloud_voice_code(true, false, true), 1);
        assert_eq!(read_aloud_voice_code(true, false, false), 2);
        assert_eq!(read_aloud_voice_code(false, false, false), 0);
        assert_eq!(read_aloud_dispose_code(false, false), 2);
    }
}
