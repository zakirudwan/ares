//! Markdown file-index text bounding, ported from `_boundIndexLines`,
//! `_boundConsecutiveQuoteDepth` and `_protectLazyQuoteLinks` in
//! `lib/core/utils/delivered_files.dart`.
//!
//! These transforms only bound the indexer's private parser copy;
//! rendering text and destinations stay exact in Dart. `None` means the
//! input shape is not claimed identical to Dart (lone line terminators
//! inside a line, or a UTF-16 slice that would split a surrogate pair),
//! so the caller falls back to the Dart original.

const LIMIT: usize = 2048;
const BLOCK_PREFIX: &str = " \t#-*+=_.)0123456789";

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// Dart `String.trim` / RegExp `\s` whitespace set.
fn is_dart_space(c: char) -> bool {
    matches!(
        c,
        '\u{0009}'..='\u{000d}'
            | '\u{0020}'
            | '\u{00a0}'
            | '\u{1680}'
            | '\u{2000}'..='\u{200a}'
            | '\u{2028}'
            | '\u{2029}'
            | '\u{202f}'
            | '\u{205f}'
            | '\u{3000}'
            | '\u{feff}'
    )
}

fn dart_trim(text: &str) -> &str {
    text.trim_matches(is_dart_space)
}

/// Slice by UTF-16 code units like Dart `substring`; `None` if a boundary
/// would split a surrogate pair.
fn utf16_slice(text: &str, start: usize, end: usize) -> Option<String> {
    let units: Vec<u16> = text.encode_utf16().collect();
    if end > units.len() || start > end {
        return None;
    }
    String::from_utf16(&units[start..end]).ok()
}

fn bound_quote_depth(line: &str) -> Option<String> {
    const RETAINED: usize = 64;
    if !line.starts_with('>') || line.contains('\t') {
        return Some(line.to_string());
    }
    let end = line.bytes().take_while(|b| *b == b'>').count();
    if end <= RETAINED {
        return Some(line.to_string());
    }
    // Both cuts are at ASCII '>' boundaries, so byte slicing is exact.
    Some(format!("{}{}", &line[..RETAINED], &line[end..]))
}

/// Port of `_boundIndexLines`.
#[flutter_rust_bridge::frb(sync)]
pub fn bound_index_lines(text: String) -> Option<String> {
    if utf16_len(&text) <= LIMIT {
        return Some(text);
    }
    let mut lines: Vec<String> = text.split('\n').map(str::to_string).collect();
    let mut changed = false;
    for line in lines.iter_mut() {
        if utf16_len(line) <= LIMIT {
            continue;
        }
        let quoted = bound_quote_depth(line)?;
        if quoted != *line {
            *line = quoted;
            changed = true;
            continue;
        }
        if line.chars().any(|c| matches!(c, '[' | ']' | '<' | '>' | '`' | '~' | '(' | ')')) {
            continue;
        }
        // Keep the block prefix so the line keeps its block kind.
        let units: Vec<u16> = line.encode_utf16().collect();
        let mut end = 0;
        while end < units.len() {
            match char::from_u32(u32::from(units[end])) {
                Some(c) if BLOCK_PREFIX.contains(c) => end += 1,
                _ => break,
            }
        }
        let prefix = utf16_slice(line, 0, end.min(16))?;
        *line = if end == units.len() {
            prefix
        } else {
            format!("{prefix}x")
        };
        changed = true;
    }
    Some(if changed { lines.join("\n") } else { text })
}

fn skip_spaces(text: &str) -> &str {
    text.trim_start_matches(is_dart_space)
}

/// `^(?:[-+*]|\d+[.)])` at the start; returns the rest.
fn strip_list_marker(text: &str) -> Option<&str> {
    let mut chars = text.chars();
    match chars.next()? {
        '-' | '+' | '*' => Some(chars.as_str()),
        c if c.is_ascii_digit() => {
            let rest = text.trim_start_matches(|c: char| c.is_ascii_digit());
            let mut rest_chars = rest.chars();
            match rest_chars.next()? {
                '.' | ')' => Some(rest_chars.as_str()),
                _ => None,
            }
        }
        _ => None,
    }
}

/// `^(?:`{3,}|~{3,}|#{1,6}\s)` on `text`.
fn starts_fence_or_heading(text: &str) -> bool {
    if text.starts_with("```") || text.starts_with("~~~") {
        return true;
    }
    let hashes = text.bytes().take_while(|b| *b == b'#').count();
    (1..=6).contains(&hashes)
        && text[hashes..].chars().next().is_some_and(is_dart_space)
}

/// Port of `_protectLazyQuoteLinks`.
#[flutter_rust_bridge::frb(sync)]
pub fn protect_lazy_quote_links(text: String) -> Option<String> {
    // Dart regex `.` and `$` treat lone \r / U+2028 / U+2029 as line
    // terminators; do not claim those shapes.
    let normalized = text.replace("\r\n", "\n");
    if normalized
        .chars()
        .any(|c| matches!(c, '\r' | '\u{2028}' | '\u{2029}'))
    {
        return None;
    }
    let mut quote_paragraph = false;
    let mut lines: Vec<String> = normalized.split('\n').map(str::to_string).collect();
    for line in lines.iter_mut() {
        // ^\s*(?:[-+*]|\d+[.)])?\s*>\s*(.*)$
        let after_indent = skip_spaces(line);
        let after_marker = strip_list_marker(after_indent).unwrap_or(after_indent);
        let quote_body = skip_spaces(after_marker).strip_prefix('>');
        if let Some(body) = quote_body {
            let mut body = skip_spaces(body);
            // replaceFirst ^(?:>\s*)+
            while let Some(rest) = body.strip_prefix('>') {
                body = skip_spaces(rest);
            }
            quote_paragraph =
                !dart_trim(body).is_empty() && !starts_fence_or_heading(body);
        } else if dart_trim(line).is_empty()
            || starts_fence_or_heading(after_indent)
            || strip_list_marker(after_indent)
                .is_some_and(|rest| rest.chars().next().is_some_and(is_dart_space))
        {
            quote_paragraph = false;
        } else if quote_paragraph {
            // ^\s*!?\[
            let rest = after_indent.strip_prefix('!').unwrap_or(after_indent);
            if rest.starts_with('[') {
                let indent_len = line.len() - after_indent.len();
                *line = format!("{}> {}", &line[..indent_len], after_indent);
            }
        }
    }
    Some(lines.join("\n"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bound_lines() {
        assert_eq!(bound_index_lines("short".into()).as_deref(), Some("short"));
        // Long plain line keeps only its block prefix plus a marker.
        let long = format!("# {}", "word ".repeat(600));
        assert_eq!(bound_index_lines(long).as_deref(), Some("# x"));
        // Long line with link syntax is left alone.
        let link = format!("[a](/x) {}", "word ".repeat(600));
        assert_eq!(bound_index_lines(link.clone()).as_deref(), Some(link.as_str()));
        // Deep quote run is bounded to 64, body retained.
        let quoted = format!("{}body {}", ">".repeat(200), "word ".repeat(600));
        let bounded = bound_index_lines(quoted).unwrap();
        assert!(bounded.starts_with(&">".repeat(64)));
        assert!(bounded[64..].starts_with("body "));
    }

    #[test]
    fn protect_lazy_links() {
        // Link-led lazy continuation of a quote paragraph gets explicit >.
        let text = "> quoted words\n[report](/tmp/r.pdf)\n";
        assert_eq!(
            protect_lazy_quote_links(text.into()).as_deref(),
            Some("> quoted words\n> [report](/tmp/r.pdf)\n")
        );
        // After a blank line it is not a lazy continuation.
        let text = "> quoted words\n\n[report](/tmp/r.pdf)\n";
        assert_eq!(protect_lazy_quote_links(text.into()).as_deref(), Some(text));
        // Fence inside quote ends the paragraph.
        let text = "> ```\n[report](/tmp/r.pdf)\n";
        assert_eq!(protect_lazy_quote_links(text.into()).as_deref(), Some(text));
        // List-led quote and image link.
        let text = "- > quoted\n  ![img](/tmp/i.png)\n";
        assert_eq!(
            protect_lazy_quote_links(text.into()).as_deref(),
            Some("- > quoted\n  > ![img](/tmp/i.png)\n")
        );
        // Lone CR is not claimed.
        assert_eq!(protect_lazy_quote_links("a\rb".into()), None);
        // CRLF is normalized like Markdown.
        assert_eq!(
            protect_lazy_quote_links("> q\r\n[a](/x)\r\n".into()).as_deref(),
            Some("> q\n> [a](/x)\n")
        );
    }
}
