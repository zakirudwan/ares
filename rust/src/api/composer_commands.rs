//! Composer dedicated-slash command decisions. Dart keeps l10n, RPC, maps,
//! objects and originals as fallback. Non-ASCII declines where Dart Unicode
//! trim/lowercase must stay exact.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

/// dedicatedSlash: 0 none, 1 sideQuestion, 2 background, 3 handoff,
/// 4 resume, -1 decline (non-ASCII).
#[flutter_rust_bridge::frb(sync)]
pub fn dedicated_slash_code(name: String) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    match name.to_ascii_lowercase().as_str() {
        "btw" => 1,
        "bg" | "background" => 2,
        "handoff" => 3,
        "resume" | "sessions" | "switch" => 4,
        _ => 0,
    }
}

/// SideAnswer.header (kind 1 sideQuestion, else background).
#[flutter_rust_bridge::frb(sync)]
pub fn side_header(kind: i32, task_id: String, question: String) -> String {
    if kind == 1 {
        let mut out = String::from("btw");
        if !question.is_empty() {
            out.push_str(&format!(" \"{question}\""));
        }
        if !task_id.is_empty() {
            out.push_str(&format!(" ({task_id})"));
        }
        out
    } else if task_id.is_empty() {
        "bg".to_string()
    } else {
        format!("bg {task_id}")
    }
}

/// SideAnswer.identity.
#[flutter_rust_bridge::frb(sync)]
pub fn side_identity(kind_name: String, task_id: String, text: String) -> String {
    format!("{kind_name}|{task_id}|{text}")
}

/// SideAnswer._line after Dart toString: strip NUL, trim.
/// ["1", trimmed] or ["0"] decline (non-ASCII at an edge).
#[flutter_rust_bridge::frb(sync)]
pub fn side_line_plan(value: String) -> Vec<String> {
    let stripped: String = value.chars().filter(|c| *c != '\0').collect();
    let edge_non_ascii = stripped.chars().next().is_some_and(|c| !c.is_ascii())
        || stripped.chars().last().is_some_and(|c| !c.is_ascii());
    if edge_non_ascii {
        return vec!["0".to_string()];
    }
    vec!["1".to_string(), trim_ascii(&stripped).to_string()]
}

/// planDedicated branch: 0 not dedicated, 1 resume, 2 usage,
/// 3 needs session, 4 request.
#[flutter_rust_bridge::frb(sync)]
pub fn plan_dedicated_code(kind: i32, arg_empty: bool, session_empty: bool) -> i32 {
    match kind {
        0 => 0,
        4 => 1,
        _ if arg_empty => 2,
        _ if session_empty => 3,
        _ => 4,
    }
}

/// RPC method for a dedicated kind (empty for resume/none).
#[flutter_rust_bridge::frb(sync)]
pub fn dedicated_method(kind: i32) -> String {
    match kind {
        1 => "prompt.btw".to_string(),
        2 => "prompt.background".to_string(),
        3 => "handoff.request".to_string(),
        _ => String::new(),
    }
}

/// Param key carrying the trimmed arg: platform for handoff, else text.
#[flutter_rust_bridge::frb(sync)]
pub fn dedicated_param_key(kind: i32) -> String {
    if kind == 3 {
        "platform".to_string()
    } else {
        "text".to_string()
    }
}

/// missingRpcMethod: 1 missing, 0 real failure, -1 decline (non-ASCII).
#[flutter_rust_bridge::frb(sync)]
pub fn missing_rpc_code(has_code: bool, code: i32, message: String) -> i32 {
    if has_code && code == -32601 {
        return 1;
    }
    if has_code && code != 4004 {
        return 0;
    }
    if !message.is_ascii() {
        return -1;
    }
    let m = message.to_ascii_lowercase();
    let unknown = m.contains("unknown method")
        || m.contains("method not found")
        || m.contains("no such method");
    if has_code {
        // 4004: only the unknown-method wording counts.
        return i32::from(unknown);
    }
    i32::from(unknown || m.contains("-32601"))
}

/// readHandoffPhase: 0 pending, 1 completed, 2 failed, 3 timedOut.
/// Milliseconds as f64 (exact for epoch ms).
#[flutter_rust_bridge::frb(sync)]
pub fn handoff_phase_code(state: String, now_ms: f64, deadline_ms: f64) -> i32 {
    match state.as_str() {
        "completed" => 1,
        "failed" => 2,
        _ if now_ms >= deadline_ms => 3,
        _ => 0,
    }
}

/// filterResume indices; [-1] decline (ragged or non-ASCII).
#[flutter_rust_bridge::frb(sync)]
pub fn filter_resume_indices(
    mut ids: Vec<String>,
    mut titles: Vec<String>,
    mut previews: Vec<String>,
    mut query: String,
) -> Vec<i32> {
    if ids.len() != titles.len() || ids.len() != previews.len() {
        return vec![-1];
    }
    if !query.is_ascii()
        || ids.iter().chain(&titles).chain(&previews).any(|s| !s.is_ascii())
    {
        return vec![-1];
    }
    // Inputs are owned and consumed, so lowercase in place: zero
    // temporary allocations per row (was up to 3 to_ascii_lowercase).
    query.make_ascii_lowercase();
    let needle = trim_ascii(&query);
    if needle.is_empty() {
        return (0..ids.len() as i32).collect();
    }
    let mut out = Vec::new();
    for i in 0..ids.len() {
        ids[i].make_ascii_lowercase();
        if ids[i].contains(needle) {
            out.push(i as i32);
            continue;
        }
        titles[i].make_ascii_lowercase();
        if titles[i].contains(needle) {
            out.push(i as i32);
            continue;
        }
        previews[i].make_ascii_lowercase();
        if previews[i].contains(needle) {
            out.push(i as i32);
        }
    }
    out
}

/// ArgumentCompletion.apply offset. Lengths/indices are Dart UTF-16 units.
#[flutter_rust_bridge::frb(sync)]
pub fn argument_apply_from(
    has_replace_from: bool,
    replace_from: i32,
    line_length: i32,
    last_space: i32,
) -> i32 {
    if has_replace_from && replace_from >= 0 && replace_from <= line_length {
        replace_from
    } else if last_space < 0 {
        line_length
    } else {
        last_space + 1
    }
}

/// parseArgumentHints rows flattened [text, label, ...] from extracted
/// texts/displays; ["-1"] decline (ragged or non-ASCII edge in a text).
#[flutter_rust_bridge::frb(sync)]
pub fn argument_hints_plan(
    texts: Vec<String>,
    displays: Vec<String>,
    has_display: Vec<bool>,
) -> Vec<String> {
    if texts.len() != displays.len() || texts.len() != has_display.len() {
        return vec!["-1".to_string()];
    }
    let mut out = Vec::new();
    for i in 0..texts.len() {
        let text = &texts[i];
        let edge_non_ascii = text.chars().next().is_some_and(|c| !c.is_ascii())
            || text.chars().last().is_some_and(|c| !c.is_ascii());
        if edge_non_ascii {
            return vec!["-1".to_string()];
        }
        let trimmed = trim_ascii(text);
        if trimmed.is_empty() {
            continue;
        }
        out.push(trimmed.to_string());
        if has_display[i] && !displays[i].is_empty() {
            out.push(displays[i].clone());
        } else {
            out.push(trimmed.to_string());
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dedicated_and_plan() {
        assert_eq!(dedicated_slash_code("BTW".into()), 1);
        assert_eq!(dedicated_slash_code("background".into()), 2);
        assert_eq!(dedicated_slash_code("switch".into()), 4);
        assert_eq!(dedicated_slash_code("nope".into()), 0);
        assert_eq!(dedicated_slash_code("btwé".into()), -1);
        assert_eq!(plan_dedicated_code(4, true, true), 1);
        assert_eq!(plan_dedicated_code(1, true, false), 2);
        assert_eq!(plan_dedicated_code(1, false, true), 3);
        assert_eq!(plan_dedicated_code(3, false, false), 4);
        assert_eq!(dedicated_method(3), "handoff.request");
        assert_eq!(dedicated_param_key(3), "platform");
        assert_eq!(side_header(1, "t1".into(), "why".into()), "btw \"why\" (t1)");
        assert_eq!(side_header(2, "".into(), "".into()), "bg");
        assert_eq!(side_line_plan(" a\0b ".into()), vec!["1", "ab"]);
        assert_eq!(side_line_plan("é".into()), vec!["0"]);
    }

    #[test]
    fn missing_filter_hints() {
        assert_eq!(missing_rpc_code(true, -32601, "".into()), 1);
        assert_eq!(missing_rpc_code(true, 4004, "Unknown method x".into()), 1);
        assert_eq!(missing_rpc_code(true, 4004, "bad input".into()), 0);
        assert_eq!(missing_rpc_code(true, -32000, "method not found".into()), 0);
        assert_eq!(missing_rpc_code(false, 0, "no such method".into()), 1);
        assert_eq!(handoff_phase_code("completed".into(), 9.0, 1.0), 1);
        assert_eq!(handoff_phase_code("pending".into(), 9.0, 1.0), 3);
        assert_eq!(
            filter_resume_indices(
                vec!["a1".into(), "b2".into()],
                vec!["Hello".into(), "Bye".into()],
                vec!["".into(), "hello there".into()],
                " HELLO ".into()
            ),
            vec![0, 1]
        );
        // integrate43 edge cases: decline wins, empty, per-field match.
        assert_eq!(
            filter_resume_indices(vec![], vec![], vec![], "x".into()),
            Vec::<i32>::new()
        );
        assert_eq!(
            filter_resume_indices(vec![], vec![], vec![], "é".into()),
            vec![-1]
        );
        assert_eq!(
            filter_resume_indices(vec!["a".into()], vec![], vec!["".into()], "a".into()),
            vec![-1]
        );
        assert_eq!(
            filter_resume_indices(
                vec!["hit".into(), "b".into()],
                vec!["".into(), "".into()],
                vec!["".into(), "é".into()],
                "hit".into()
            ),
            vec![-1]
        );
        assert_eq!(
            filter_resume_indices(
                vec!["A1".into(), "b2".into(), "c3".into()],
                vec!["".into(), "Title".into(), "".into()],
                vec!["".into(), "".into(), "Prev".into()],
                " \t".into()
            ),
            vec![0, 1, 2]
        );
        assert_eq!(
            filter_resume_indices(
                vec!["A1".into(), "b2".into(), "c3".into()],
                vec!["".into(), "Title".into(), "".into()],
                vec!["".into(), "".into(), "Prev".into()],
                "prev".into()
            ),
            vec![2]
        );
        assert_eq!(
            filter_resume_indices(
                vec!["short".into()],
                vec!["".into()],
                vec!["".into()],
                "muchlongerneedle".into()
            ),
            Vec::<i32>::new()
        );
        assert_eq!(argument_apply_from(false, 0, 10, 4), 5);
        assert_eq!(argument_apply_from(true, 99, 10, -1), 10);
        assert_eq!(
            argument_hints_plan(
                vec![" fr ".into(), " ".into(), "x".into()],
                vec!["Friendly".into(), "".into(), "".into()],
                vec![true, false, true]
            ),
            vec!["fr", "Friendly", "x", "x"]
        );
    }
}
