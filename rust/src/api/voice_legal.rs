//! Voice transcription guards and public legal link plans.
//!
//! File IO, dashboard calls, URL launching and Dart originals stay in Dart.

/// Recording size guard: non-empty and at most 6 MiB.
/// Size arrives as f64, exact for any real file length.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_size_ok(size: f64) -> bool {
    size > 0.0 && size <= (6 * 1024 * 1024) as f64
}

/// Transcription result plan: empty vec declines to Dart (non-ASCII
/// transcript, whose Dart trim semantics differ), one empty string is
/// an invalid result, one non-empty string is the trimmed transcript.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_result_plan(ok: bool, transcript: Option<String>) -> Vec<String> {
    if !ok {
        return vec![String::new()];
    }
    let Some(text) = transcript else {
        return vec![String::new()];
    };
    if !text.is_ascii() {
        return Vec::new();
    }
    let trimmed = text.trim_matches(|c: char| {
        matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
    });
    vec![trimmed.to_string()]
}

/// Public legal link URL: 1 privacy policy, 2 AI output report,
/// empty string for any other code (Dart original stays fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn legal_link_url(code: i32) -> String {
    match code {
        1 => "https://github.com/rusty4444/hermes-android/blob/main/PRIVACY.md"
            .to_string(),
        2 => "https://github.com/rusty4444/hermes-android/issues/new?title=Ares+AI+output+report&body=Describe+the+AI+output+and+why+it+was+unsafe+or+offensive.+Do+not+include+private+chats%2C+credentials%2C+personal+data+or+attachment+paths."
            .to_string(),
        _ => String::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn voice_guards_match_dart() {
        assert!(!voice_size_ok(0.0));
        assert!(voice_size_ok(4.0));
        assert!(voice_size_ok((6 * 1024 * 1024) as f64));
        assert!(!voice_size_ok((6 * 1024 * 1024 + 1) as f64));
        assert_eq!(
            voice_result_plan(true, Some("  Recognized words  ".into())),
            vec!["Recognized words".to_string()]
        );
        assert_eq!(
            voice_result_plan(true, Some("   ".into())),
            vec![String::new()]
        );
        assert_eq!(voice_result_plan(false, Some("x".into())), vec![String::new()]);
        assert_eq!(voice_result_plan(true, None), vec![String::new()]);
        assert!(voice_result_plan(true, Some(" café ".into())).is_empty());
    }

    #[test]
    fn legal_links_match_dart() {
        assert!(legal_link_url(1).ends_with("/PRIVACY.md"));
        assert!(legal_link_url(2).contains("/issues/new?title=Ares+AI"));
        assert_eq!(legal_link_url(0), "");
    }
}
