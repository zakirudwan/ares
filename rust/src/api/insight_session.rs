//! Gateway-insight and session-model decisions. Dart keeps maps,
//! objects and originals as fallback; non-ASCII text declines so
//! Dart UTF-16 length, substring and Unicode trim stay exact.

const LIMIT: f64 = 9_007_199_254_740_992.0;

fn ascii(s: &str) -> bool {
    s.is_ascii()
}
fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}
fn truncate(s: &str, max: usize) -> String {
    if s.len() <= max {
        s.to_string()
    } else {
        format!("{}…", &s[..max - 1])
    }
}

/// Reasoning event: 0 append, 1 replace, -1 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn reasoning_event_code(event: String) -> i32 {
    match event.as_str() {
        "reasoning.delta" => 0,
        "reasoning.available" => 1,
        _ => -1,
    }
}

/// Safe text: ["1", text], ["0"] null/empty, ["-1"] decline.
/// `trim` mirrors safeLine; without it only emptiness is trimmed.
#[flutter_rust_bridge::frb(sync)]
pub fn insight_safe_text_plan(
    has_value: bool,
    value: String,
    max_length: i32,
    trim: bool,
) -> Vec<String> {
    if !has_value {
        return vec!["0".into()];
    }
    if !ascii(&value) || max_length < 1 {
        return vec!["-1".into()];
    }
    let safe: String = value.chars().filter(|c| *c != '\0').collect();
    let body = if trim { trim_ascii(&safe) } else { &safe };
    if trim_ascii(body).is_empty() {
        return vec!["0".into()];
    }
    vec!["1".into(), truncate(body, max_length as usize)]
}

/// Apply reasoning update; ["-1"] declines non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn reasoning_apply_plan(mode: i32, current: String, text: String) -> Vec<String> {
    if !ascii(&current) || !ascii(&text) {
        return vec!["-1".into()];
    }
    let combined = if mode == 1 {
        text
    } else {
        format!("{current}{text}")
    };
    vec!["1".into(), truncate(&combined, 20000)]
}

/// Interim seal: ["1", sealed, startsNew 0/1], ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn interim_transition_plan(
    current: String,
    interim: String,
    already_streamed: bool,
) -> Vec<String> {
    if !ascii(&current) || !ascii(&interim) {
        return vec!["-1".into()];
    }
    let safe: String = interim.chars().filter(|c| *c != '\0').collect();
    let mut sealed = current.clone();
    if !safe.is_empty() && current != safe && !current.ends_with(&safe) {
        if !already_streamed {
            sealed = format!("{current}{safe}");
        } else if current.is_empty() || safe.starts_with(&current) {
            sealed = safe;
        }
    }
    let starts = i32::from(!trim_ascii(&sealed).is_empty());
    vec!["1".into(), sealed, starts.to_string()]
}

/// Notice event: 0 background, 1 review, -1 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn notice_event_code(event: String) -> i32 {
    match event.as_str() {
        "background.complete" => 0,
        "review.summary" => 1,
        _ => -1,
    }
}

/// Notification level index (info/success/warning/error).
#[flutter_rust_bridge::frb(sync)]
pub fn notification_level_code(level: String) -> i32 {
    match level.as_str() {
        "success" => 1,
        "warn" => 2,
        "error" => 3,
        _ => 0,
    }
}

/// TTL ms: [1, ms], [0] none, [-1] decline inexact.
#[flutter_rust_bridge::frb(sync)]
pub fn notification_ttl_plan(is_num: bool, value: f64) -> Vec<i32> {
    if !is_num || !(value > 0.0) {
        return vec![0];
    }
    if !value.is_finite() || value.abs() > LIMIT {
        return vec![-1];
    }
    // Dart toInt truncates toward zero; ms fits Duration via f64 in Dart,
    // but the plan carries i32, so decline beyond it.
    let ms = value.trunc();
    if ms > i32::MAX as f64 {
        return vec![-1];
    }
    vec![1, ms as i32]
}

/// Subagent flags bitmask: 1 complete, 2 failed, 4 interrupted,
/// 8 succeeded. Phase index 4 is completed.
#[flutter_rust_bridge::frb(sync)]
pub fn subagent_flags_code(phase: i32, has_status: bool, status: String) -> i32 {
    let complete = phase == 4;
    let mut flags = i32::from(complete);
    if has_status && (status == "failed" || status == "error") {
        flags |= 2;
    }
    if has_status && (status == "interrupted" || status == "cancelled") {
        flags |= 4;
    }
    if complete && (!has_status || status == "completed") {
        flags |= 8;
    }
    flags
}

/// Opaque id: 1 valid, 0 invalid, -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn opaque_id_code(is_string: bool, value: String) -> i32 {
    if !is_string {
        return 0;
    }
    if !ascii(&value) {
        return -1;
    }
    let bad = value.is_empty()
        || value.len() > 512
        || trim_ascii(&value) != value
        || value == "."
        || value == ".."
        || value.bytes().any(|b| b <= 0x1f || b == 0x7f);
    i32::from(!bad)
}

/// Task match by runtime id or durable aliases; empty = absent.
#[flutter_rust_bridge::frb(sync)]
pub fn subagent_matches_code(
    a_id: String,
    b_id: String,
    a_child: String,
    a_latest: String,
    b_child: String,
    b_latest: String,
) -> i32 {
    if a_id == b_id {
        return 1;
    }
    let a = [a_child, a_latest];
    let b = [b_child, b_latest];
    i32::from(
        a.iter()
            .any(|x| !x.is_empty() && b.iter().any(|y| x == y)),
    )
}

/// Subagent event: [terminal, phase, live] or [-1] not subagent.
#[flutter_rust_bridge::frb(sync)]
pub fn subagent_event_plan(event: String, has_status: bool, status: String) -> Vec<i32> {
    if !event.starts_with("subagent.") {
        return vec![-1];
    }
    let terminal_status = has_status
        && matches!(
            status.as_str(),
            "completed" | "failed" | "error" | "interrupted" | "cancelled"
        );
    let terminal = event == "subagent.complete" || terminal_status;
    let phase = if terminal {
        4
    } else {
        match event.as_str() {
            "subagent.spawn_requested" => 0,
            "subagent.thinking" => 2,
            "subagent.tool" => 3,
            _ => 1,
        }
    };
    let live = matches!(
        event.as_str(),
        "subagent.thinking" | "subagent.text" | "subagent.tool"
    );
    vec![i32::from(terminal), phase, i32::from(live)]
}

/// Untitled cron shell: 1 yes, 0 no, -1 decline non-ASCII preview.
#[flutter_rust_bridge::frb(sync)]
pub fn untitled_cron_code(
    source: String,
    known_count: bool,
    message_count: i32,
    has_preview: bool,
    preview: String,
    title: String,
) -> i32 {
    if !ascii(&preview) {
        return -1;
    }
    i32::from(
        source == "cron"
            && known_count
            && message_count == 0
            && !has_preview
            && trim_ascii(&preview).is_empty()
            && (title.is_empty() || title == "Untitled"),
    )
}


/// Session numeric readers. Kind: 0 other, 1 num, 2 string.
/// Mode: 0 asDouble, 1 asInt, 2 amount. Returns [1, value],
/// [0] amount-null, [-1] decline (non-ASCII / inexact / Dart
/// double.tryParse forms Rust cannot mirror exactly).
#[flutter_rust_bridge::frb(sync)]
pub fn session_number_plan(mode: i32, kind: i32, num: f64, text: String) -> Vec<f64> {
    let parsed: Option<f64> = match kind {
        1 => Some(num),
        2 => {
            if !ascii(&text) {
                return vec![-1.0];
            }
            let t = trim_ascii(&text);
            // Dart accepts hex ints, Infinity/NaN words, leading +;
            // decline anything but plain decimal for exact parity.
            let plain = !t.is_empty()
                && t.bytes()
                    .all(|b| b.is_ascii_digit() || matches!(b, b'+' | b'-' | b'.' | b'e' | b'E'));
            if !plain {
                return vec![-1.0];
            }
            match mode {
                1 => match t.parse::<i64>() {
                    Ok(v) if (v as f64).abs() <= LIMIT => Some(v as f64),
                    _ => return vec![-1.0],
                },
                _ => match t.parse::<f64>() {
                    Ok(v) => Some(v),
                    Err(_) => None,
                },
            }
        }
        _ => None,
    };
    match mode {
        0 => vec![1.0, parsed.unwrap_or(0.0)],
        1 => match parsed {
            Some(v) if v.is_finite() && v.abs() <= LIMIT => vec![1.0, v.trunc()],
            Some(_) => vec![-1.0],
            None => vec![1.0, 0.0],
        },
        _ => match parsed {
            Some(v) if v.is_finite() && v >= 0.0 => vec![1.0, v],
            _ => vec![0.0],
        },
    }
}

/// Active verdict mirroring Session.fromJson liveness.
#[flutter_rust_bridge::frb(sync)]
pub fn session_active_code(
    ignore_is_active: bool,
    is_active_is_bool: bool,
    is_active: bool,
    ended_is_null: bool,
    now_seconds: f64,
    last_active: f64,
) -> i32 {
    if !ignore_is_active && is_active_is_bool {
        return i32::from(is_active);
    }
    i32::from(ended_is_null && (now_seconds - last_active) < 300.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn insight_decisions() {
        assert_eq!(reasoning_event_code("reasoning.delta".into()), 0);
        assert_eq!(reasoning_event_code("x".into()), -1);
        assert_eq!(
            insight_safe_text_plan(true, " a\0b ".into(), 4000, true),
            vec!["1", "ab"]
        );
        assert_eq!(insight_safe_text_plan(true, "  ".into(), 10, false), vec!["0"]);
        assert_eq!(insight_safe_text_plan(true, "é".into(), 10, true), vec!["-1"]);
        assert_eq!(
            interim_transition_plan("ab".into(), "bc".into(), true),
            vec!["1", "ab", "1"]
        );
        assert_eq!(subagent_flags_code(4, true, "failed".into()), 1 | 2);
        assert_eq!(opaque_id_code(true, " a".into()), 0);
        assert_eq!(opaque_id_code(true, "a/b".into()), 1);
        assert_eq!(
            subagent_event_plan("subagent.tool".into(), false, String::new()),
            vec![0, 3, 1]
        );
        assert_eq!(notification_ttl_plan(true, 1500.9), vec![1, 1500]);
    }
    #[test]
    fn session_decisions() {
        assert_eq!(
            untitled_cron_code("cron".into(), true, 0, false, " ".into(), "Untitled".into()),
            1
        );
        assert_eq!(session_number_plan(0, 2, 0.0, "2.5".into()), vec![1.0, 2.5]);
        assert_eq!(session_number_plan(1, 1, 3.9, String::new()), vec![1.0, 3.0]);
        assert_eq!(session_number_plan(2, 1, -1.0, String::new()), vec![0.0]);
        assert_eq!(session_number_plan(0, 2, 0.0, "0x10".into()), vec![-1.0]);
        assert_eq!(session_active_code(false, false, false, true, 1000.0, 800.0), 1);
        assert_eq!(session_active_code(false, true, false, true, 1000.0, 999.0), 0);
    }
}
