//! Port of the text transforms in `lib/core/utils/message_content.dart`:
//! JSON-escaped newline normalisation and raw tool-result stripping.
//! Same passes, same order as Dart; the Dart originals stay as fallback.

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

/// Dart `normaliseDisplayText`: literal `\r\n`, then `\n`, then `\r`
/// two-character sequences become real newlines, in that order.
#[flutter_rust_bridge::frb(sync)]
pub fn normalise_display_text(text: String) -> String {
    if !text.contains("\\n") && !text.contains("\\r") {
        return text;
    }
    text.replace("\\r\\n", "\n")
        .replace("\\n", "\n")
        .replace("\\r", "\n")
}

fn looks_like_tool_result_text(text: &str) -> bool {
    let trimmed = text.trim_start_matches(is_dart_space);
    trimmed.starts_with("<untrusted_tool_result")
        || trimmed.contains("<untrusted_tool_result")
        || trimmed.starts_with("{\"tool_call_id\"")
        || trimmed.starts_with("{\"toolCallId\"")
}

const OPEN: &str = "<untrusted_tool_result";
const CLOSE: &str = "</untrusted_tool_result>";

fn is_word_char(c: char) -> bool {
    c.is_ascii_alphanumeric() || c == '_'
}

/// Remove `<untrusted_tool_result\b[^>]*>[\s\S]*?</untrusted_tool_result>`
/// matches, left to right and non-overlapping, like Dart `replaceAll`.
fn strip_blocks(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    loop {
        let Some(start) = rest.find(OPEN) else {
            out.push_str(rest);
            return out;
        };
        let after_open = &rest[start + OPEN.len()..];
        // \b after the tag name: next char must not be a word char.
        let boundary = after_open.chars().next().is_none_or(|c| !is_word_char(c));
        let matched_end = if boundary {
            after_open
                .find('>')
                .and_then(|gt| {
                    let body = &after_open[gt + 1..];
                    body.find(CLOSE).map(|end| start + OPEN.len() + gt + 1 + end + CLOSE.len())
                })
        } else {
            None
        };
        match matched_end {
            Some(end) => {
                out.push_str(&rest[..start]);
                rest = &rest[end..];
            }
            None => {
                // No match at this candidate; regex would advance one
                // position and try the next candidate.
                let advance = start + OPEN.len();
                out.push_str(&rest[..advance]);
                rest = &rest[advance..];
            }
        }
    }
}

/// Dart `stripToolResultText`.
#[flutter_rust_bridge::frb(sync)]
pub fn strip_tool_result_text(text: String) -> String {
    let normalised = normalise_display_text(text);
    let stripped = strip_blocks(&normalised);
    let stripped = dart_trim(&stripped);
    if looks_like_tool_result_text(stripped) {
        return String::new();
    }
    stripped.to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalise_escaped_newlines() {
        assert_eq!(normalise_display_text("a\\nb".into()), "a\nb");
        assert_eq!(normalise_display_text("a\\r\\nb".into()), "a\nb");
        assert_eq!(normalise_display_text("a\\rb".into()), "a\nb");
        assert_eq!(normalise_display_text("plain".into()), "plain");
        // Order matters: \\r\\n collapses to one newline, not two.
        assert_eq!(normalise_display_text("\\r\\n\\n".into()), "\n\n");
    }

    #[test]
    fn strip_tool_result_blocks() {
        assert_eq!(
            strip_tool_result_text(
                "<untrusted_tool_result source=\"web_extract\">raw</untrusted_tool_result>"
                    .into()
            ),
            ""
        );
        assert_eq!(
            strip_tool_result_text(
                "Here is the answer.\n<untrusted_tool_result>raw</untrusted_tool_result>\nDone."
                    .into()
            ),
            "Here is the answer.\n\nDone."
        );
        // Two blocks, non-greedy: text between them survives.
        assert_eq!(
            strip_tool_result_text(
                "a<untrusted_tool_result>x</untrusted_tool_result>mid<untrusted_tool_result>y</untrusted_tool_result>b"
                    .into()
            ),
            "amidb"
        );
        // No word boundary after the tag name: not a block, but the
        // leftover still looks like a tool result, so it is suppressed.
        assert_eq!(
            strip_tool_result_text("<untrusted_tool_resultx>raw</untrusted_tool_resultx>".into()),
            ""
        );
        // Unclosed block: no regex match, suppressed by the looks-like check.
        assert_eq!(
            strip_tool_result_text("hi <untrusted_tool_result>raw".into()),
            ""
        );
        assert_eq!(strip_tool_result_text("  hello  ".into()), "hello");
        assert_eq!(
            strip_tool_result_text("{\"tool_call_id\":\"1\"}".into()),
            ""
        );
    }
}
