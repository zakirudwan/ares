//! NextGen slash command classification plans.
//!
//! Gateway calls, l10n labels and Dart originals stay in Dart.

/// Local command code: 1 new/reset/stop/model, 0 other.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_slash_local_code(name: String) -> i32 {
    i32::from(matches!(name.as_str(), "new" | "reset" | "stop" | "model"))
}

/// Screen command code: 1 kanban, 2 bots, 0 other.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_slash_screen_code(name: String) -> i32 {
    match name.as_str() {
        "kanban" => 1,
        "bots" => 2,
        _ => 0,
    }
}

/// Error mask: 1 method-not-found, 2 dispatch redirect,
/// 4 not dispatchable. Message matching is ASCII case-insensitive;
/// non-ASCII messages decline -1 for Dart regex semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_slash_error_mask(code: i32, has_reason: bool, message: String) -> i32 {
    if !message.is_ascii() {
        return -1;
    }
    let lower = message.to_ascii_lowercase();
    let mut mask = 0;
    if code == -32601 {
        mask |= 1;
    }
    if !has_reason && code == 4018 && message.contains("use command.dispatch") {
        mask |= 2;
    }
    if lower.contains("not a quick/plugin/skill command")
        || lower.contains("not a quick/plugin/bundle/skill command")
    {
        mask |= 4;
    }
    mask
}

/// Strip ANSI CSI sequences: ESC [ parameter bytes, intermediate
/// bytes, final byte. Incomplete sequences stay as typed.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_strip_ansi_plan(text: String) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{1b}' && i + 1 < chars.len() && chars[i + 1] == '[' {
            let mut j = i + 2;
            while j < chars.len() && ('\u{30}'..='\u{3f}').contains(&chars[j]) {
                j += 1;
            }
            while j < chars.len() && ('\u{20}'..='\u{2f}').contains(&chars[j]) {
                j += 1;
            }
            if j < chars.len() && ('\u{40}'..='\u{7e}').contains(&chars[j]) {
                i = j + 1;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slash_codes_match_dart() {
        assert_eq!(ng_slash_local_code("stop".into()), 1);
        assert_eq!(ng_slash_local_code("kanban".into()), 0);
        assert_eq!(ng_slash_screen_code("bots".into()), 2);
        assert_eq!(ng_slash_error_mask(-32601, true, "x".into()), 1);
        assert_eq!(
            ng_slash_error_mask(4018, false, "use command.dispatch".into()),
            2
        );
        assert_eq!(
            ng_slash_error_mask(1, false, "Not a quick/plugin/bundle/skill command".into()),
            4
        );
        assert_eq!(ng_slash_error_mask(1, false, "é".into()), -1);
    }

    #[test]
    fn strip_ansi_matches_dart() {
        assert_eq!(ng_strip_ansi_plan("\u{1b}[31mred\u{1b}[0m".into()), "red");
        assert_eq!(ng_strip_ansi_plan("\u{1b}[31".into()), "\u{1b}[31");
        assert_eq!(ng_strip_ansi_plan("plain é".into()), "plain é");
    }
}
