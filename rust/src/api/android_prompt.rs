//! Android prompt context framing plans.
//!
//! The exact suffix bytes and all payload handling stay in
//! Dart with the original logic as fallback. Only the
//! append and strip decisions move. Non-ASCII input declines
//! so Dart Unicode trim and lowercase semantics stay exact.

const BARE_CONTROLS: &[&str] = &[
    "stop",
    "cancel",
    "pause",
    "quit",
    "exit",
    "stop talking",
    "stop listening",
    "stop voice chat",
    "end voice chat",
];

fn control_form(trimmed: &str) -> String {
    let lower = trimmed.to_ascii_lowercase();
    lower
        .trim_matches(|c: char| matches!(c, '.' | ',' | '!' | '?' | ';' | ':') || c.is_ascii_whitespace() || c == '"' || c == '\'')
        .to_string()
}

/// Append-suffix plan for a model turn: 1 append the Dart
/// suffix, 0 return the text unchanged, -1 decline
/// non-ASCII input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn android_prompt_append_code(text: String, stop_phrases: Vec<String>) -> i32 {
    if !text.is_ascii() || stop_phrases.iter().any(|p| !p.is_ascii()) {
        return -1;
    }
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.starts_with('/') {
        return 0;
    }
    let control = control_form(trimmed);
    if BARE_CONTROLS.contains(&control.as_str()) {
        return 0;
    }
    if stop_phrases
        .iter()
        .any(|phrase| phrase.trim().to_ascii_lowercase() == control)
    {
        return 0;
    }
    1
}

/// Strip-suffix plan: 1 remove one Dart suffix, 0 keep the
/// text unchanged, -1 decline non-ASCII input. The suffix
/// itself is passed in so its exact bytes stay owned by
/// Dart; only the decision moves.
#[flutter_rust_bridge::frb(sync)]
pub fn android_prompt_strip_code(text: String, suffix: String) -> i32 {
    if !text.is_ascii() || !suffix.is_ascii() {
        return -1;
    }
    if text.trim_start().starts_with('/') {
        return 0;
    }
    i32::from(text.ends_with(&suffix))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn android_prompt_matches_dart() {
        assert_eq!(android_prompt_append_code("hello".into(), vec![]), 1);
        assert_eq!(android_prompt_append_code("  ".into(), vec![]), 0);
        assert_eq!(android_prompt_append_code("/help".into(), vec![]), 0);
        assert_eq!(android_prompt_append_code("Stop!".into(), vec![]), 0);
        assert_eq!(
            android_prompt_append_code("...stop talking...".into(), vec![]),
            0
        );
        assert_eq!(
            android_prompt_append_code(
                "quiet now".into(),
                vec![" Quiet Now ".to_string()]
            ),
            0
        );
        assert_eq!(
            android_prompt_append_code("caf\u{e9}".into(), vec![]),
            -1
        );
        assert_eq!(
            android_prompt_strip_code("hi\n\n[note]".into(), "\n\n[note]".into()),
            1
        );
        assert_eq!(
            android_prompt_strip_code("/hi\n\n[note]".into(), "\n\n[note]".into()),
            0
        );
        assert_eq!(
            android_prompt_strip_code("hi".into(), "\n\n[note]".into()),
            0
        );
    }
}
