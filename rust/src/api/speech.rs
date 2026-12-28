//! Spoken-reply sanitizer, ported from `sanitizeTextForSpeech` in
//! `lib/core/utils/speech_text.dart` (itself a mirror of Hermes Desktop's
//! `lib/speech-text.ts`).
//!
//! Emoji, fenced/inline code, links, thinking prefixes, URLs, MEDIA:
//! paths, identifier-dense tokens, markdown tables, and line-break
//! flattening are stripped or rewritten so a reply reads as clean prose.
//! The Dart original runs a dozen regex passes per completed sentence on
//! the UI isolate; this port runs the same passes, in the same order,
//! in Rust. Dart computes the original first and returns it for short
//! or pre-declined shapes; for longer text this port is an exact-oracle
//! check, and a native failure or mismatch is a fail-loud plan error
//! (`SpeechTextPlanError` throws in Dart) — it does not fall back to
//! the Dart original at that layer, though a caller catching
//! generically may still fall back.

use fancy_regex::Regex;
use std::sync::OnceLock;

fn regex(pattern: &str) -> Regex {
    Regex::new(pattern).expect("static speech pattern")
}

macro_rules! cached_regex {
    ($name:ident, $pattern:expr) => {
        fn $name() -> &'static Regex {
            static RE: OnceLock<Regex> = OnceLock::new();
            RE.get_or_init(|| regex($pattern))
        }
    };
}

cached_regex!(
    emoji_re,
    "(?:[\\u{1F000}-\\u{1FAFF}\\u{2600}-\\u{27BF}]|[\\u{FE0F}\\u{200D}]|[\\u{E0020}-\\u{E007F}])+"
);
cached_regex!(fenced_code_re, "```[\\s\\S]*?(?:```|$)");
cached_regex!(inline_code_re, "`([^`]+)`");
cached_regex!(markdown_link_re, "\\[([^\\]]+)\\]\\(([^)]+)\\)");
cached_regex!(paragraph_break_re, "[ \\t]*\n{2,}[ \\t]*");
cached_regex!(
    punctuated_paragraph_break_re,
    "([.!?])([*_~`>\"'’”)}\\]]*)[ \\t]*\n{2,}[ \\t]*"
);
cached_regex!(soft_break_re, "[ \\t]*\n[ \\t]*");
cached_regex!(
    media_path_re,
    "[ \\t]*MEDIA:\\S+?(?=[.,;:!?)\\]]*(?:\\s|$))"
);
cached_regex!(line_final_colon_re, "(?m):\\s*$");
cached_regex!(
    thinking_prefix_re,
    "(?i)^\\s*(?:\\([^)\\n]{1,48}\\)\\s*)?(?:processing|thinking|reasoning|analyzing|pondering|contemplating|musing|cogitating|ruminating|deliberating|mulling|reflecting|computing|synthesizing|formulating|brainstorming)\\.\\.\\.\\s*"
);
cached_regex!(url_re, "(?i)\\bhttps?://\\S+");
cached_regex!(
    filename_ext_re,
    "(?i)[\\w.-]{0,60}\\.(?:wav|ogg|mp3|flac|m4a|aac|py|pyc|ts|tsx|js|jsx|mjs|cjs|json|yaml|yml|toml|md|mdx|txt|csv|xlsx|xls|pdf|png|jpg|jpeg|gif|webp|svg|log|sql|sh|bash|zsh|rs|go|java|rb|php|html|css|lock|tar|gz|zip|db|sqlite|sqlite3|onnx|pt|bin|env|ini|conf|cfg|xml|dart|kt|swift|m|mm|h|hpp|c|cpp|cc|cxx|java|kt|kts|ipynb|lua|r|pl|pm|pas|asm|s|f|for|jl|zig|ex|exs|hs|scala|groovy|dart)\\b"
);
cached_regex!(
    uuid_re,
    "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
);
cached_regex!(
    hash_prefix_hex_re,
    "(?i)\\b(?:sha(?:-?256|-?512|-?1|3)?|blake2[ab]?|md5|crc32?)[:\\s]+[0-9a-fA-F]{7,64}"
);
cached_regex!(hex_run_re, "[0-9a-fA-F]{7,64}");
cached_regex!(identifier_token_re, "[A-Za-z0-9_./~@-]+");
cached_regex!(date_token_re, "^\\d{4}[-/]\\d{1,2}(?:[-/]\\d{1,2})?$");
cached_regex!(table_delimiter_cell_re, "^:?-{3,}:?$");
cached_regex!(heading_re, "(?m)^#{1,6}\\s+");
cached_regex!(emphasis_chars_re, "[*_~>#]");
cached_regex!(list_marker_re, "(?m)^\\s*[-+*]\\s+");
cached_regex!(trailing_colon_re, ":\\s*$");
cached_regex!(whitespace_run_re, "\\s+");
cached_regex!(crlf_re, "\r\n?");
cached_regex!(hyphenated_break_re, "(\\p{L})-\n(\\p{L})");
cached_regex!(speakable_header_end_re, "[.!?:]$");
cached_regex!(escaped_pipe_re, "\\\\\\|");
cached_regex!(path_prefix_re, "^(?:~/|\\.\\.?/|/)");
cached_regex!(digit_re, "\\d");
cached_regex!(indentation_re, "^[ \\t]*");

fn replace_all(re: &Regex, text: &str, replacement: &str) -> String {
    re.replace_all(text, replacement).into_owned()
}

fn replace_all_mapped<F: Fn(&fancy_regex::Captures) -> String>(
    re: &Regex,
    text: &str,
    map: F,
) -> String {
    let mut out = String::with_capacity(text.len());
    let mut last = 0;
    for captures in re.captures_iter(text).flatten() {
        let whole = captures.get(0).expect("whole match");
        out.push_str(&text[last..whole.start()]);
        out.push_str(&map(&captures));
        last = whole.end();
    }
    out.push_str(&text[last..]);
    out
}

fn is_dense_identifier(token: &str) -> bool {
    if token.contains('@') || date_token_re().is_match(token).unwrap_or(false) {
        return false; // email addresses, dates
    }
    if path_prefix_re().is_match(token).unwrap_or(false) {
        return true; // filesystem paths
    }
    let has_digit = digit_re().is_match(token).unwrap_or(false);
    if token.contains('/') && (filename_ext_re().is_match(token).unwrap_or(false) || has_digit) {
        return true; // paths and dense model IDs
    }
    if filename_ext_re().is_match(token).unwrap_or(false)
        || uuid_re().is_match(token).unwrap_or(false)
    {
        return true;
    }
    if hex_run_re().is_match(token).unwrap_or(false) && has_digit {
        return true;
    }
    if !has_digit {
        return false;
    }
    let seps = ['_', '.', '/']
        .iter()
        .filter(|c| token.contains(**c))
        .count();
    let hyphens = token.matches('-').count();
    if seps >= 2 || hyphens >= 2 {
        return true; // v2.1.0-beta.3, Llama-3.3-70B
    }
    token.contains('/') || (hyphens >= 1 && seps >= 1)
}

fn prune_identifier_tokens(text: &str) -> String {
    let without_hashes = replace_all(hash_prefix_hex_re(), text, " ");
    replace_all_mapped(identifier_token_re(), &without_hashes, |captures| {
        let token = captures.get(0).expect("whole match").as_str();
        if is_dense_identifier(token) {
            " ".to_string()
        } else {
            token.to_string()
        }
    })
}

fn is_unescaped_pipe(row: &[char], index: usize) -> bool {
    let mut backslashes = 0;
    let mut cursor = index;
    while cursor > 0 && row[cursor - 1] == '\\' {
        backslashes += 1;
        cursor -= 1;
    }
    backslashes % 2 == 0
}

fn split_markdown_table_cells(row: &str) -> Vec<String> {
    let chars: Vec<char> = row.chars().collect();
    // Work in char indexes, then map back to byte offsets for slicing.
    let byte_offsets: Vec<usize> = row
        .char_indices()
        .map(|(index, _)| index)
        .chain([row.len()])
        .collect();
    let mut cells = Vec::new();
    let mut cell_start = 0;
    for index in 0..chars.len() {
        if chars[index] == '|' && is_unescaped_pipe(&chars, index) {
            cells.push(
                row[byte_offsets[cell_start]..byte_offsets[index]]
                    .trim()
                    .to_string(),
            );
            cell_start = index + 1;
        }
    }
    cells.push(row[byte_offsets[cell_start]..].trim().to_string());
    cells
}

struct MarkdownTableRow {
    blockquote_depth: usize,
    cells: Vec<String>,
}

fn parse_markdown_table_row(line: &str) -> Option<MarkdownTableRow> {
    let mut row = line;
    let mut blockquote_depth = 0;
    loop {
        let indentation = indentation_re()
            .find(row)
            .ok()
            .flatten()
            .map(|m| m.as_str())
            .unwrap_or("");
        if indentation.contains('\t') || indentation.chars().count() > 3 {
            return None;
        }
        row = &row[indentation.len()..];
        if !row.starts_with('>') {
            break;
        }
        blockquote_depth += 1;
        row = &row[1..];
        if let Some(stripped) = row.strip_prefix(' ') {
            row = stripped;
        }
    }
    let mut row = row.trim_end();
    let chars: Vec<char> = row.chars().collect();
    let pipe_indexes: Vec<usize> = chars
        .iter()
        .enumerate()
        .filter(|(index, ch)| **ch == '|' && is_unescaped_pipe(&chars, *index))
        .map(|(index, _)| index)
        .collect();
    if pipe_indexes.is_empty() {
        return None;
    }
    let has_leading_pipe = pipe_indexes[0] == 0;
    let has_trailing_pipe = *pipe_indexes.last().expect("non-empty") == chars.len() - 1;
    if has_leading_pipe {
        row = &row[1..];
    }
    if has_trailing_pipe {
        row = &row[..row.len() - 1];
    }
    let cells = split_markdown_table_cells(row);
    if cells.len() < 2 && !(has_leading_pipe && has_trailing_pipe && cells.len() == 1) {
        return None;
    }
    Some(MarkdownTableRow {
        blockquote_depth,
        cells,
    })
}

fn speakable_table_header(cells: &[String]) -> String {
    let header = cells
        .iter()
        .map(|cell| replace_all(escaped_pipe_re(), cell, " ").trim().to_string())
        .filter(|cell| !cell.is_empty())
        .collect::<Vec<_>>()
        .join(", ");
    if header.is_empty() || speakable_header_end_re().is_match(&header).unwrap_or(false) {
        header
    } else {
        format!("{header}.")
    }
}

fn summarize_markdown_tables(text: &str) -> String {
    let normalized = replace_all(crlf_re(), text, "\n");
    let lines: Vec<&str> = normalized.split('\n').collect();
    let mut table_lines = std::collections::HashSet::new();
    let mut headers = std::collections::HashMap::new();

    let mut index = 1;
    while index < lines.len() {
        let delimiter_row = parse_markdown_table_row(lines[index]);
        let header_row = parse_markdown_table_row(lines[index - 1]);
        let is_table = match (&delimiter_row, &header_row) {
            (Some(delimiter), Some(header)) => {
                delimiter
                    .cells
                    .iter()
                    .all(|cell| table_delimiter_cell_re().is_match(cell).unwrap_or(false))
                    && header.cells.len() == delimiter.cells.len()
                    && header.blockquote_depth == delimiter.blockquote_depth
            }
            _ => false,
        };
        if !is_table {
            index += 1;
            continue;
        }
        let delimiter = delimiter_row.expect("checked");
        let header = header_row.expect("checked");
        table_lines.insert(index - 1);
        table_lines.insert(index);
        headers.insert(index - 1, speakable_table_header(&header.cells));

        let mut row_index = index + 1;
        while row_index < lines.len() {
            match parse_markdown_table_row(lines[row_index]) {
                Some(body) if body.blockquote_depth == delimiter.blockquote_depth => {
                    table_lines.insert(row_index);
                    row_index += 1;
                }
                _ => break,
            }
        }
        index = row_index;
    }

    lines
        .iter()
        .enumerate()
        .flat_map(|(entry, line)| {
            if !table_lines.contains(&entry) {
                vec![line.to_string()]
            } else if let Some(header) = headers.get(&entry) {
                vec![header.clone()]
            } else {
                Vec::new()
            }
        })
        .collect::<Vec<_>>()
        .join("\n")
}

fn normalize_line_breaks(text: &str) -> String {
    let text = replace_all(crlf_re(), text, "\n");
    let text = replace_all_mapped(hyphenated_break_re(), &text, |captures| {
        format!(
            "{}{}",
            captures.get(1).expect("group 1").as_str(),
            captures.get(2).expect("group 2").as_str()
        )
    });
    let text = replace_all_mapped(punctuated_paragraph_break_re(), &text, |captures| {
        format!(
            "{}{} ",
            captures.get(1).expect("group 1").as_str(),
            captures.get(2).expect("group 2").as_str()
        )
    });
    let text = replace_all(paragraph_break_re(), &text, ". ");
    replace_all(soft_break_re(), &text, " ")
}

/// Rewrite a reply for a spoken voice: no markdown, no code, no links, no
/// thinking preamble, no stale headings, no URL/PATH/identifier noise.
/// Mirrors Dart `sanitizeTextForSpeech`.
#[flutter_rust_bridge::frb(sync)]
pub fn sanitize_text_for_speech(text: String) -> String {
    // Tables first: their right-align marker is a trailing colon (":-").
    let without_tables = summarize_markdown_tables(&text);

    // Close line-final colons BEFORE newlines are flattened.
    let pre = replace_all(line_final_colon_re(), &without_tables, ".");

    let normalized = normalize_line_breaks(&pre);
    let text = replace_all(fenced_code_re(), &normalized, "");
    let text = replace_all(thinking_prefix_re(), &text, " ");
    let text = replace_all_mapped(markdown_link_re(), &text, |captures| {
        captures.get(1).expect("group 1").as_str().to_string()
    });
    let text = replace_all_mapped(inline_code_re(), &text, |captures| {
        captures.get(1).expect("group 1").as_str().to_string()
    });
    let text = replace_all(url_re(), &text, "");
    let text = replace_all(media_path_re(), &text, "");
    let text = replace_all(emoji_re(), &text, " ");
    let without_identifiers = prune_identifier_tokens(&text);

    let text = replace_all(heading_re(), &without_identifiers, "");
    let text = replace_all(emphasis_chars_re(), &text, "");
    let text = replace_all(list_marker_re(), &text, "");
    let text = replace_all(trailing_colon_re(), &text, ".");
    let text = replace_all(whitespace_run_re(), &text, " ");
    text.trim().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_markdown_and_code() {
        assert_eq!(
            sanitize_text_for_speech(
                "# Title\n\nHello **world**, see [docs](https://x.dev/a) and `code`.".to_string()
            ),
            "Title. Hello world, see docs and code."
        );
        assert_eq!(
            sanitize_text_for_speech("Before\n```dart\nvar x = 1;\n```\nAfter.".to_string()),
            "Before After."
        );
    }

    #[test]
    fn strips_thinking_urls_and_identifiers() {
        assert_eq!(
            sanitize_text_for_speech(
                "Thinking... The file report.pdf is at https://example.com/x today.".to_string()
            ),
            "The file is at today."
        );
    }

    #[test]
    fn table_becomes_header() {
        assert_eq!(
            sanitize_text_for_speech(
                "Results:\n\n| Model | Price |\n| --- | ---: |\n| a | 1 |\n\nDone.".to_string()
            ),
            "Results. Model, Price. Done."
        );
    }

    #[test]
    fn emoji_and_media_paths() {
        assert_eq!(
            sanitize_text_for_speech("Great 🎉 MEDIA:/tmp/out.png done".to_string()),
            "Great done"
        );
    }
}
