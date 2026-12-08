//! Slash-command catalogue and result decisions.
//! Dart keeps the wire maps, objects and the original implementations as
//! fallback. Non-ASCII input declines ([""] / -1) wherever Dart
//! trim/lowercase/whitespace Unicode semantics could differ.

fn is_unicode_ws(c: char) -> bool {
    matches!(c, '\u{85}' | '\u{a0}' | '\u{1680}' | '\u{2000}'..='\u{200a}'
        | '\u{2028}' | '\u{2029}' | '\u{202f}' | '\u{205f}' | '\u{3000}' | '\u{feff}')
}

const ASCII_WS: &[char] = &[' ', '\t', '\n', '\x0b', '\x0c', '\r'];

/// _text: [] non-string, ["0"] decline, ["1", text] value.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_text_plan(value: Option<String>) -> Vec<String> {
    let Some(value) = value else { return Vec::new() };
    let cleaned: String = value.chars().filter(|c| *c != '\0').collect();
    let trimmed = cleaned.trim_matches(ASCII_WS);
    if trimmed.chars().next().is_some_and(is_unicode_ws)
        || trimmed.chars().last().is_some_and(is_unicode_ws)
    {
        return vec!["0".into()];
    }
    vec!["1".into(), trimmed.to_string()]
}

/// _resultText: [] non-string, ["0"] decline, ["1", text] value.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_result_text_plan(value: Option<String>) -> Vec<String> {
    let Some(value) = value else { return Vec::new() };
    let cleaned: String = value.chars().filter(|c| *c != '\0').collect();
    let trimmed = cleaned.trim_end_matches(ASCII_WS);
    if trimmed.chars().last().is_some_and(is_unicode_ws) {
        return vec!["0".into()];
    }
    vec!["1".into(), trimmed.to_string()]
}

fn bare_name(value: &str) -> Option<Option<String>> {
    if !value.is_ascii() {
        return None; // decline
    }
    let mut name = value.trim_matches(ASCII_WS);
    while let Some(rest) = name.strip_prefix('/') {
        name = rest;
    }
    if name.is_empty() || name.chars().any(|c| ASCII_WS.contains(&c)) {
        return Some(None);
    }
    Some(Some(name.to_string()))
}

/// _bareName: [] invalid/non-string, [""] decline, [name] bare token.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_bare_name_plan(value: Option<String>) -> Vec<String> {
    let Some(value) = value else { return Vec::new() };
    match bare_name(&value) {
        None => vec![String::new()],
        Some(None) => Vec::new(),
        Some(Some(name)) => vec![name],
    }
}

/// _canonicalName: [] invalid/non-string, [""] decline, [name] lowercased.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_canonical_name_plan(value: Option<String>) -> Vec<String> {
    let Some(value) = value else { return Vec::new() };
    match bare_name(&value) {
        None => vec![String::new()],
        Some(None) => Vec::new(),
        Some(Some(name)) => vec![name.to_ascii_lowercase()],
    }
}

/// canonicalName: [""] decline, [name] alias-resolved lowercased name
/// (empty when the input is not a bare token and no alias applies).
#[flutter_rust_bridge::frb(sync)]
pub fn slash_canonical_resolve_plan(name: String, alias: Option<String>) -> Vec<String> {
    let bare = match bare_name(&name) {
        None => return vec![String::new()],
        Some(Some(n)) => n.to_ascii_lowercase(),
        Some(None) => String::new(),
    };
    match alias {
        None => vec![bare],
        Some(target) => {
            if !target.is_ascii() {
                return vec![String::new()];
            }
            vec![target.to_ascii_lowercase()]
        }
    }
}

/// argument_mode hint: 0 none/other, 1 options, 2 text, 3 mixed, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_argument_mode_code(value: Option<String>) -> i32 {
    let plan = slash_text_plan(value);
    match plan.get(1).map(String::as_str) {
        None if plan.is_empty() => 0,
        None => -1,
        Some("options") => 1,
        Some("text") => 2,
        Some("mixed") => 3,
        Some(_) => 0,
    }
}

fn with_warning(text: &str, warning: &str) -> String {
    if warning.is_empty() {
        text.to_string()
    } else if text.is_empty() {
        warning.to_string()
    } else {
        format!("{text}\n\n{warning}")
    }
}

/// SlashCommandResult.fromResult over the extracted wire fields:
/// [""] decline, else [kind, text, display, notice, alias_target] with
/// kind 0 exec, 1 prompt, 2 prefill.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn slash_result_plan(
    output: Option<String>,
    warning: Option<String>,
    kind: Option<String>,
    message: Option<String>,
    display: Option<String>,
    notice: Option<String>,
    target: Option<String>,
) -> Vec<String> {
    let text_of = |v: Option<String>| -> Option<String> {
        let plan = slash_result_text_plan(v);
        match plan.get(1) {
            Some(s) => Some(s.clone()),
            None if plan.is_empty() => Some(String::new()),
            None => None,
        }
    };
    let (Some(output), Some(warning), Some(kind), Some(message), Some(display), Some(notice), Some(target)) = (
        text_of(output),
        text_of(warning),
        text_of(kind),
        text_of(message),
        text_of(display),
        text_of(notice),
        text_of(target),
    ) else {
        return vec![String::new()];
    };
    if !kind.is_ascii() {
        return vec![String::new()];
    }
    let kind = kind.to_ascii_lowercase();
    let trim = |s: &str| -> Option<String> {
        // Dart .trim() on already result-text-cleaned values.
        let t = s.trim_matches(ASCII_WS);
        if t.chars().next().is_some_and(is_unicode_ws)
            || t.chars().last().is_some_and(is_unicode_ws)
        {
            None
        } else {
            Some(t.to_string())
        }
    };
    let directive = |slash_target: bool| -> String {
        if !display.is_empty() {
            return display.clone();
        }
        if !notice.is_empty() {
            return notice.clone();
        }
        if !slash_target || target.is_empty() {
            return String::new();
        }
        if target.starts_with('/') {
            target.clone()
        } else {
            format!("/{target}")
        }
    };
    let plan = |k: i32, text: String, display: String, notice: String, alias: String| {
        vec![k.to_string(), text, display, notice, alias]
    };
    if !output.is_empty() {
        return plan(0, with_warning(&output, &warning), String::new(), String::new(), String::new());
    }
    match kind.as_str() {
        "skill" | "send" => {
            if message.is_empty() {
                plan(0, String::new(), String::new(), String::new(), String::new())
            } else {
                let (Some(d), Some(n)) = (trim(&display), trim(&notice)) else {
                    return vec![String::new()];
                };
                plan(1, message, d, n, String::new())
            }
        }
        "prefill" => {
            if message.is_empty() {
                plan(0, String::new(), String::new(), String::new(), String::new())
            } else {
                let Some(n) = trim(&notice) else {
                    return vec![String::new()];
                };
                plan(2, message, String::new(), n, String::new())
            }
        }
        "alias" => {
            let Some(t) = trim(&target) else {
                return vec![String::new()];
            };
            let alias = if t.is_empty() || t.starts_with('/') {
                t
            } else {
                format!("/{t}")
            };
            plan(0, with_warning(&directive(true), &warning), String::new(), String::new(), alias)
        }
        _ => plan(0, with_warning(&directive(false), &warning), String::new(), String::new(), String::new()),
    }
}

/// SlashCommandNotice.identity.
#[flutter_rust_bridge::frb(sync)]
pub fn slash_notice_identity(command: String, observed_at: i64) -> String {
    format!("{command}|{observed_at}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_and_text() {
        assert_eq!(slash_bare_name_plan(Some("  //Help ".into())), ["Help"]);
        assert_eq!(slash_canonical_name_plan(Some("/HELP".into())), ["help"]);
        assert!(slash_bare_name_plan(Some("two words".into())).is_empty());
        assert!(slash_bare_name_plan(Some("///".into())).is_empty());
        assert!(slash_bare_name_plan(None).is_empty());
        assert_eq!(slash_bare_name_plan(Some("/héllo".into())), [""]);
        assert_eq!(slash_text_plan(Some(" a\0b ".into())), ["1", "ab"]);
        assert_eq!(slash_text_plan(Some("\u{a0}x".into())), ["0"]);
        assert_eq!(slash_result_text_plan(Some("  x \n".into())), ["1", "  x"]);
        assert_eq!(
            slash_canonical_resolve_plan("/Alias".into(), Some("Real".into())),
            ["real"]
        );
        assert_eq!(slash_canonical_resolve_plan("no good".into(), None), [""]);
        assert_eq!(slash_argument_mode_code(Some(" text ".into())), 2);
        assert_eq!(slash_argument_mode_code(Some("bogus".into())), 0);
        assert_eq!(slash_notice_identity("/status".into(), 42), "/status|42");
    }

    #[test]
    fn results() {
        let p = slash_result_plan(
            Some("done".into()), Some("warn".into()), Some("send".into()),
            None, None, None, None,
        );
        assert_eq!(p, ["0", "done\n\nwarn", "", "", ""]);
        let p = slash_result_plan(
            None, None, Some("SKILL".into()), Some("go".into()),
            Some(" shown ".into()), Some(" note ".into()), None,
        );
        assert_eq!(p, ["1", "go", "shown", "note", ""]);
        let p = slash_result_plan(
            None, None, Some("alias".into()), None,
            Some("see".into()), None, Some("real args".into()),
        );
        assert_eq!(p, ["0", "see", "", "", "/real args"]);
        let p = slash_result_plan(None, None, Some("prefill".into()), Some("".into()), None, None, None);
        assert_eq!(p, ["0", "", "", "", ""]);
        let p = slash_result_plan(None, None, Some("exec".into()), None, None, Some("n".into()), None);
        assert_eq!(p, ["0", "n", "", "", ""]);
    }
}
