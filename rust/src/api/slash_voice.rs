//! Slash-command controller and voice-recording controller decisions.
//! Dart keeps catalogues, recorder, timers, objects and originals as fallback.

fn ascii_ws(c: char) -> bool {
    matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
}

/// Query plan: ["1", query], ["0"] = not a slash token, ["-1"] = decline
/// (non-ASCII, so Dart Unicode \s semantics stay exact).
#[flutter_rust_bridge::frb(sync)]
pub fn slash_query_plan(text: String) -> Vec<String> {
    if !text.is_ascii() {
        return vec!["-1".into()];
    }
    if !text.starts_with('/') {
        return vec!["0".into()];
    }
    if text.len() > 1 && text.chars().any(ascii_ws) {
        return vec!["0".into()];
    }
    vec!["1".into(), text[1..].to_string()]
}

/// Name plan: ["1", name], ["0"] = not a command, ["-1"] = decline when the
/// leading token is non-ASCII (arguments may be anything).
#[flutter_rust_bridge::frb(sync)]
pub fn slash_name_plan(text: String) -> Vec<String> {
    if !text.starts_with('/') {
        return vec!["0".into()];
    }
    let token: String = text.chars().take_while(|c| !ascii_ws(*c)).collect();
    if !token.is_ascii() {
        return vec!["-1".into()];
    }
    let name = &token[1..];
    if name.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), name.to_string()]
    }
}

fn bare(name: &str, trim: bool) -> Vec<String> {
    if !name.is_ascii() {
        return vec!["0".into()];
    }
    let s = if trim {
        name.trim_matches(ascii_ws)
    } else {
        name
    };
    vec![
        "1".into(),
        s.trim_start_matches('/').to_ascii_lowercase(),
    ]
}

/// Bare name (trim, strip slashes, lowercase): ["1", bare] or ["0"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_bare_plan(name: String) -> Vec<String> {
    bare(&name, true)
}

/// Refusal-memory name (strip slashes, lowercase, NO trim, as in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn slash_refused_plan(name: String) -> Vec<String> {
    bare(&name, false)
}

/// Dropdown visible: open and (no catalogue error or local commands exist).
#[flutter_rust_bridge::frb(sync)]
pub fn slash_open_code(open: bool, has_error: bool, local_empty: bool) -> i32 {
    i32::from(open && (!has_error || !local_empty))
}

/// Catalogue counts as loaded with a catalogue, or an error plus locals.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_loaded_code(has_catalog: bool, has_error: bool, local_empty: bool) -> i32 {
    i32::from(has_catalog || (has_error && !local_empty))
}

/// Match indices: prefix matches first, then contains, capped at limit.
/// [-1] declines non-ASCII names/query or a negative limit.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_matches_indices(mut names: Vec<String>, mut query: String, limit: i32) -> Vec<i32> {
    if limit < 0 || !query.is_ascii() || names.iter().any(|n| !n.is_ascii()) {
        return vec![-1];
    }
    let limit = limit as usize;
    let mut out: Vec<i32> = Vec::with_capacity(limit.min(names.len()));
    if query.is_empty() {
        for i in 0..names.len().min(limit) {
            out.push(i as i32);
        }
        return out;
    }
    query.make_ascii_lowercase();
    for name in &mut names {
        name.make_ascii_lowercase();
    }
    for pass in 0..2 {
        for (i, lower) in names.iter().enumerate() {
            if out.len() == limit {
                return out;
            }
            let hit = if pass == 0 {
                lower.starts_with(&query)
            } else {
                !lower.starts_with(&query) && lower.contains(&query)
            };
            if hit {
                out.push(i as i32);
            }
        }
    }
    out
}

/// ensureCatalog: 0 = false now, 1 = true now, 2 = join flight, 3 = load.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_ensure_code(
    disposed: bool,
    has_catalog: bool,
    has_error: bool,
    has_flight: bool,
) -> i32 {
    if disposed {
        0
    } else if has_catalog {
        1
    } else if has_error {
        0
    } else if has_flight {
        2
    } else {
        3
    }
}

/// Load outcome: 0 = discard (disposed/stale), 1 = apply success,
/// 2 = apply error keeping open state, 3 = apply error and close.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_load_code(
    disposed: bool,
    generation_current: bool,
    success: bool,
    local_empty: bool,
) -> i32 {
    if disposed || !generation_current {
        0
    } else if success {
        1
    } else if local_empty {
        3
    } else {
        2
    }
}

/// updateText: 0 = close, 1 = open without loading, 2 = open and ensure.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_update_code(
    has_query: bool,
    open: bool,
    same_query: bool,
    has_catalog: bool,
) -> i32 {
    if !has_query {
        return 0;
    }
    let opening = !open || !same_query;
    if opening || !has_catalog {
        2
    } else {
        1
    }
}

/// Screen stays awake only while recording in the foreground, not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_awake_code(
    recording: bool,
    busy: bool,
    backgrounded: bool,
    disposed: bool,
) -> i32 {
    i32::from(recording && !busy && !backgrounded && !disposed)
}

/// Start gate: 1 = proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_start_code(
    disposed: bool,
    backgrounded: bool,
    busy: bool,
    recording: bool,
    has_draft: bool,
) -> i32 {
    i32::from(!disposed && !backgrounded && !busy && !recording && !has_draft)
}

/// Stop gate: 1 = proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_stop_code(recording: bool, busy: bool) -> i32 {
    i32::from(recording && !busy)
}

/// Resume: 0 = no, 1 = duration limit reached, 2 = proceed (10 minute cap).
#[flutter_rust_bridge::frb(sync)]
pub fn voice_resume_code(
    disposed: bool,
    backgrounded: bool,
    busy: bool,
    recording: bool,
    has_draft: bool,
    elapsed_ms: f64,
) -> i32 {
    if disposed || backgrounded || busy || recording || !has_draft {
        0
    } else if elapsed_ms >= 600_000.0 {
        1
    } else {
        2
    }
}

/// Tick: 1 = stop at the 10 minute cap, 0 = just notify.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_tick_code(elapsed_ms: f64) -> i32 {
    i32::from(elapsed_ms >= 600_000.0)
}

/// Playback toggle: 0 = no, 1 = pause, 2 = play.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_play_code(has_draft: bool, busy: bool, recording: bool, playing: bool) -> i32 {
    if !has_draft || busy || recording {
        0
    } else if playing {
        1
    } else {
        2
    }
}

/// Discard gate: 1 = proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_discard_code(busy: bool) -> i32 {
    i32::from(!busy)
}

/// Send gate: 1 = proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_send_code(has_draft: bool, busy: bool, recording: bool, disposed: bool) -> i32 {
    i32::from(has_draft && !busy && !recording && !disposed)
}

/// Acceptance receipt counts once, only while still accepting.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_receipt_code(accepted: bool, disposed: bool, accepting: bool) -> i32 {
    i32::from(!accepted && !disposed && accepting)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slash_decisions_match_dart() {
        assert_eq!(slash_query_plan("/".into()), vec!["1", ""]);
        assert_eq!(slash_query_plan("/mod".into()), vec!["1", "mod"]);
        assert_eq!(slash_query_plan("/model gpt".into()), vec!["0"]);
        assert_eq!(slash_query_plan("https://x".into()), vec!["0"]);
        assert_eq!(slash_query_plan("/é".into()), vec!["-1"]);
        assert_eq!(slash_name_plan("/yolo on".into()), vec!["1", "yolo"]);
        assert_eq!(slash_name_plan("/".into()), vec!["0"]);
        assert_eq!(slash_name_plan("/title é".into()), vec!["1", "title"]);
        assert_eq!(slash_bare_plan("  //YOLO ".into()), vec!["1", "yolo"]);
        assert_eq!(slash_refused_plan(" //YOLO ".into()), vec!["1", " //yolo "]);
        assert_eq!(slash_open_code(true, true, true), 0);
        assert_eq!(slash_open_code(true, true, false), 1);
        assert_eq!(slash_loaded_code(false, true, false), 1);
        assert_eq!(
            slash_matches_indices(
                vec!["model".into(), "more".into(), "remote".into()],
                "mo".into(),
                8
            ),
            vec![0, 1, 2]
        );
        assert_eq!(
            slash_matches_indices(vec!["a".into()], "é".into(), 8),
            vec![-1]
        );
        // integrate46 pins: decline scan penuh sebelum early-exit apa pun.
        let f = |names: Vec<&str>, q: &str, limit: i32| {
            slash_matches_indices(
                names.into_iter().map(String::from).collect(),
                q.into(),
                limit,
            )
        };
        assert_eq!(f(vec!["model", "éclair"], "mo", 1), vec![-1]);
        assert_eq!(f(vec!["é"], "", 0), vec![-1]);
        assert_eq!(f(vec!["a"], "é", 0), vec![-1]);
        assert_eq!(f(vec!["a"], "a", -1), vec![-1]);
        assert_eq!(f(vec!["abc", "é"], "z", 8), vec![-1]);
        assert_eq!(f(vec!["model"], "mo", 0), Vec::<i32>::new());
        assert_eq!(f(vec!["model"], "", 0), Vec::<i32>::new());
        assert_eq!(f(vec!["b", "a", "c"], "", 2), vec![0, 1]);
        assert_eq!(f(vec!["b", "a", "c"], "", 8), vec![0, 1, 2]);
        assert_eq!(f(vec![], "", 8), Vec::<i32>::new());
        assert_eq!(
            f(vec!["Model", "MORE", "remote", "xmo", "MO"], "Mo", 8),
            vec![0, 1, 4, 2, 3]
        );
        assert_eq!(
            f(vec!["xmo", "model", "more", "remote", "mo"], "MO", 3),
            vec![1, 2, 4]
        );
        assert_eq!(
            f(vec!["xmo", "model", "more", "remote", "mo"], "MO", 4),
            vec![1, 2, 4, 0]
        );
        assert_eq!(f(vec!["moa", "mob", "xmo"], "mo", 2), vec![0, 1]);
        assert_eq!(f(vec!["MO", "mo", "xmo"], "mo", 8), vec![0, 1, 2]);
        assert_eq!(f(vec!["MO", "mo", "xmo"], "mo", 2), vec![0, 1]);
        assert_eq!(f(vec!["mo"], "mo", i32::MAX), vec![0]);
        assert_eq!(f(vec!["", "m", "mo"], "mo", 8), vec![2]);
        assert_eq!(slash_ensure_code(false, false, false, true), 2);
        assert_eq!(slash_load_code(false, true, false, true), 3);
        assert_eq!(slash_update_code(true, true, true, true), 1);
        assert_eq!(slash_update_code(true, false, false, true), 2);
    }

    #[test]
    fn voice_decisions_match_dart() {
        assert_eq!(voice_awake_code(true, false, false, false), 1);
        assert_eq!(voice_awake_code(true, true, false, false), 0);
        assert_eq!(voice_start_code(false, false, false, false, false), 1);
        assert_eq!(voice_start_code(false, false, false, false, true), 0);
        assert_eq!(voice_stop_code(true, false), 1);
        assert_eq!(
            voice_resume_code(false, false, false, false, true, 600_000.0),
            1
        );
        assert_eq!(voice_resume_code(false, false, false, false, true, 1.0), 2);
        assert_eq!(voice_tick_code(599_999.0), 0);
        assert_eq!(voice_play_code(true, false, false, true), 1);
        assert_eq!(voice_play_code(true, false, false, false), 2);
        assert_eq!(voice_discard_code(true), 0);
        assert_eq!(voice_send_code(true, false, false, false), 1);
        assert_eq!(voice_receipt_code(false, false, true), 1);
        assert_eq!(voice_receipt_code(true, false, true), 0);
    }
}
