//! Port of `isLikelyEcho` in `lib/core/utils/barge_echo.dart` for
//! ASCII input. Non-ASCII returns `None` so Dart keeps its Unicode
//! lowercase/letter semantics; the Dart original stays as fallback.

const MIN_FRAGMENT_LENGTH: usize = 10;

fn normalize(text: &str) -> String {
    let lower = text.to_ascii_lowercase();
    let mut out = String::with_capacity(lower.len());
    let mut last_space = true; // trims leading whitespace too
    for c in lower.chars() {
        if matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r') {
            if !last_space {
                out.push(' ');
                last_space = true;
            }
        } else {
            out.push(c);
            last_space = false;
        }
    }
    if out.ends_with(' ') {
        out.pop();
    }
    out
}

fn words(text: &str) -> String {
    let cleaned: String = text
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c.is_ascii_whitespace() {
                c.to_ascii_lowercase()
            } else {
                ' '
            }
        })
        .collect();
    normalize(&cleaned)
}

fn bigram_ratio(a: &str, b: &str) -> f64 {
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    fn set(s: &str) -> Vec<u16> {
        let mut v: Vec<u16> = s
            .as_bytes()
            .windows(2)
            .map(|w| u16::from_be_bytes([w[0], w[1]]))
            .collect();
        v.sort_unstable();
        v.dedup();
        v
    }
    let a_set = set(a);
    let b_set = set(b);
    if a_set.is_empty() && b_set.is_empty() {
        return if a == b { 1.0 } else { 0.0 };
    }
    let overlap = a_set.iter().filter(|x| b_set.binary_search(x).is_ok()).count();
    let union = a_set.len() + b_set.len() - overlap;
    if union == 0 {
        0.0
    } else {
        overlap as f64 / union as f64
    }
}

fn is_opening_echo(transcript: &str, spoken: &str) -> bool {
    let a = words(transcript);
    let b = words(spoken);
    if a.is_empty() || b.is_empty() {
        return false;
    }
    if b == a || b.starts_with(&format!("{a} ")) {
        return true;
    }
    let parts: Vec<&str> = a.split(' ').collect();
    if parts.len() > 1 {
        let settled = parts[..parts.len() - 1].join(" ");
        if b.starts_with(&format!("{settled} "))
            && b[settled.len() + 1..].starts_with(parts[parts.len() - 1])
        {
            return true;
        }
    }
    if a.len() < 4 || b.len() < a.len() {
        return false;
    }
    bigram_ratio(&a, &b[..a.len()]) >= 0.5
}

/// Dart `isLikelyEcho`; `None` for non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn is_likely_echo(transcript: String, spoken: String) -> Option<bool> {
    if !transcript.is_ascii() || !spoken.is_ascii() {
        return None;
    }
    let a = normalize(&transcript);
    let b = normalize(&spoken);
    if a.is_empty() || b.is_empty() {
        return Some(false);
    }
    if bigram_ratio(&a, &b) >= 0.5 {
        return Some(true);
    }
    if a.len() < MIN_FRAGMENT_LENGTH {
        return Some(is_opening_echo(&transcript, &spoken));
    }
    if a.len() < b.len() {
        for start in 0..=(b.len() - a.len()) {
            if bigram_ratio(&a, &b[start..start + a.len()]) >= 0.5 {
                return Some(true);
            }
        }
    }
    Some(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn echo(t: &str, s: &str) -> Option<bool> {
        is_likely_echo(t.into(), s.into())
    }

    #[test]
    fn echo_cases() {
        assert_eq!(
            echo(
                "The quick brown fox jumps over the lazy dog",
                "The quick brown fox jumps over the lazy dog"
            ),
            Some(true)
        );
        assert_eq!(
            echo(
                "quick brown fox jumps",
                "In a story about the quick brown fox jumps over the lazy dog we find the quick brown fox jumps again"
            ),
            Some(true)
        );
        assert_eq!(
            echo("stop", "The quick brown fox jumps over the lazy dog"),
            Some(false)
        );
        assert_eq!(
            echo("wait, one moment", "The quick brown fox jumps over the lazy dog"),
            Some(false)
        );
        assert_eq!(echo("", "hello"), Some(false));
        assert_eq!(echo("hello", ""), Some(false));
        assert_eq!(echo("no", "Now I will check the calendar."), Some(false));
        assert_eq!(
            echo("sure he", "Sure, here is the weather for Paris today."),
            Some(true)
        );
        assert_eq!(echo("halo", "halo dunia"), Some(true));
        // Non-ASCII falls back to Dart.
        assert_eq!(echo("héllo", "héllo world"), None);
    }
}
