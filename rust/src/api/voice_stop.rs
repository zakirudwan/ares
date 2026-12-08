//! Voice stop-word matching from `lib/core/utils/voice_stop_word.dart`.
//!
//! Dart keeps the original matcher as fallback when the native library
//! is unavailable or a plan declines. Input with non-ASCII characters
//! other than the curly quotes Dart strips declines, so Dart keeps its
//! Unicode lowercase/trim semantics.

const STOP_PHRASES: &[&str] = &[
    "stop",
    "stop it",
    "stop that",
    "stop now",
    "stop me",
    "stop please",
    "shut up",
    "quiet down",
    "keep quiet",
    "be quiet",
    "be silent",
    "enough",
    "done",
    "cancel",
    "quit",
    "halt",
    "pause",
    "end",
    "finish",
    "over",
    "close it",
    "cut it",
    "hold it",
    "quietly stop",
    "stop quietly",
    "be quiet please",
];

const LEADING_GRAMMAR: &[&str] = &[
    "",
    "please ",
    "just ",
    "please just ",
    "be ",
    "please be ",
    "just be ",
    "can you ",
    "could you ",
    "would you ",
    "can i ",
    "could i ",
    "would i ",
    "shut ",
    "please shut ",
    "just shut ",
];

const TRAILING_FILLERS: &[&str] = &[
    "please",
    "thanks",
    "thank you",
    "thank",
    "ok",
    "okay",
    "alright",
    "hey",
    "now",
    "then",
    "there",
    "so",
    "slowly",
    "quietly",
    "gentle",
    "just",
    "quiet",
    "silent",
    "silently",
    "hold on",
    "hold it",
];

fn normalize(text: &str) -> Option<String> {
    if text
        .chars()
        .any(|c| !c.is_ascii() && c != '\u{201c}' && c != '\u{201d}')
    {
        return None;
    }
    let lowered = text.to_ascii_lowercase();
    let trimmed = lowered.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    let stripped = trimmed.trim_end_matches(['.', '!', '?', ',', ';', ':']);
    let stripped = stripped.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    let unquoted: String = stripped
        .chars()
        .filter(|c| !matches!(c, '"' | '\'' | '\u{201c}' | '\u{201d}'))
        .collect();
    let mut squashed = String::with_capacity(unquoted.len());
    let mut in_space = false;
    for c in unquoted.chars() {
        if c.is_ascii_whitespace() || c == '\u{b}' {
            if !in_space {
                squashed.push(' ');
            }
            in_space = true;
        } else {
            squashed.push(c);
            in_space = false;
        }
    }
    Some(
        squashed
            .trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}')
            .to_string(),
    )
}

/// Dart `normalizeUtterance`: `[]` decline, else `[normalized]`.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_normalize_utterance(text: String) -> Vec<String> {
    normalize(&text).map(|value| vec![value]).unwrap_or_default()
}

/// Dart `isStopWordTurn`: -1 decline, 0 no, 1 yes.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_is_stop_word_turn(text: String) -> i32 {
    let Some(utterance) = normalize(&text) else {
        return -1;
    };
    if utterance.is_empty() {
        return 0;
    }
    for phrase in STOP_PHRASES {
        for prefix in LEADING_GRAMMAR {
            let candidate = format!("{prefix}{phrase}");
            let candidate = candidate.trim();
            if utterance == candidate {
                return 1;
            }
            for filler in TRAILING_FILLERS {
                if utterance == format!("{candidate} {filler}") {
                    return 1;
                }
                for filler2 in TRAILING_FILLERS {
                    if utterance == format!("{candidate} {filler} {filler2}") {
                        return 1;
                    }
                }
            }
        }
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_matches_dart_order() {
        assert_eq!(
            voice_normalize_utterance("  Please   STOP it. ".into()),
            vec!["please stop it".to_string()]
        );
        // Quote removal happens after trailing-punctuation stripping,
        // so the period survives here exactly as in Dart.
        assert_eq!(
            voice_normalize_utterance("\u{201c}stop.\u{201d}".into()),
            vec!["stop.".to_string()]
        );
        assert!(voice_normalize_utterance("arrête".into()).is_empty());
    }

    #[test]
    fn stop_matching_matches_dart() {
        assert_eq!(voice_is_stop_word_turn("Please stop it.".into()), 1);
        assert_eq!(voice_is_stop_word_turn("stop".into()), 1);
        assert_eq!(voice_is_stop_word_turn("can you be quiet please".into()), 1);
        assert_eq!(voice_is_stop_word_turn("please stop the file download".into()), 0);
        assert_eq!(voice_is_stop_word_turn("".into()), 0);
        assert_eq!(voice_is_stop_word_turn("arrête".into()), -1);
    }
}
