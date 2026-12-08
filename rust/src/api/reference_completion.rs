//! Composer reference completion decisions.
//!
//! Dart keeps localized metadata, gateway payload maps, chip
//! objects and the original logic as fallback. Non-ASCII text
//! declines so Dart UTF-16 indices and Unicode lowercase stay
//! exact.

const KINDS: [&str; 6] = ["file", "folder", "url", "image", "tool", "git"];
const SIMPLE: [&str; 2] = ["diff", "staged"];

fn unquote(value: &str) -> &str {
    let bytes = value.as_bytes();
    if bytes.len() >= 2 {
        let quote = bytes[0];
        if matches!(quote, b'"' | b'\'' | b'`') && bytes[bytes.len() - 1] == quote {
            return &value[1..value.len() - 1];
        }
    }
    value
}

fn leaf(value: &str) -> String {
    let trimmed = unquote(value);
    match trimmed
        .rsplit(['\\', '/'])
        .find(|part| !part.is_empty())
    {
        Some(part) => part.to_string(),
        None => trimmed.to_string(),
    }
}

/// Starter row indices into kinds then simple references:
/// [-1] decline non-ASCII, [] when the query contains a colon
/// or nothing matches.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_starter_plan(query: String) -> Vec<i32> {
    if !query.is_ascii() {
        return vec![-1];
    }
    let needle = query.to_ascii_lowercase();
    if needle.contains(':') {
        return Vec::new();
    }
    let mut rows = Vec::new();
    for (index, kind) in KINDS.iter().chain(SIMPLE.iter()).enumerate() {
        if needle.is_empty() || kind.starts_with(&needle) {
            rows.push(index as i32);
        }
    }
    rows
}

/// Path completion word: a bare kind asks for that kind listing.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_path_word(query: String) -> String {
    if KINDS.contains(&query.as_str()) {
        format!("@{query}:")
    } else {
        format!("@{query}")
    }
}

/// Include flags [session, cwd] for path completion params.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_params_plan(session_id: String, cwd: String) -> Vec<i32> {
    vec![
        i32::from(!session_id.is_empty()),
        i32::from(!cwd.is_empty()),
    ]
}

/// Classify a completion as [kind, label]; [""] decline for
/// non-ASCII or newline text so Dart regex semantics apply.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_classify_plan(text: String) -> Vec<String> {
    if !text.is_ascii() || text.contains('\n') {
        return vec![String::new()];
    }
    for kind in KINDS {
        let prefix = format!("@{kind}:");
        if let Some(rest) = text.strip_prefix(&prefix) {
            let label = if rest.is_empty() {
                prefix
            } else {
                leaf(rest)
            };
            return vec![kind.to_string(), label];
        }
    }
    vec!["simple".to_string(), text]
}

fn is_token_char(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || byte == b'_'
}

fn value_end(text: &[u8], start: usize) -> usize {
    if start >= text.len() {
        return start;
    }
    let quote = text[start];
    if matches!(quote, b'"' | b'\'' | b'`') {
        return match text[start + 1..].iter().position(|b| *b == quote) {
            Some(offset) => start + 1 + offset + 1,
            None => text.len(),
        };
    }
    let mut index = start;
    while index < text.len() && !matches!(text[index], b' ' | b'\n' | b'\t') {
        index += 1;
    }
    index
}

/// Reference chips flattened [start, end, kind_code] where
/// kind_code indexes kinds then simple references; [-1]
/// decline non-ASCII so Dart UTF-16 indices stay exact.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_chips_plan(text: String) -> Vec<i32> {
    if !text.is_ascii() {
        return vec![-1];
    }
    let bytes = text.as_bytes();
    let mut plan = Vec::new();
    let mut index = 0usize;
    while index < bytes.len() {
        let Some(offset) = bytes[index..].iter().position(|b| *b == b'@') else {
            break;
        };
        let at = index + offset;
        let rest = &text[at + 1..];
        let mut chip: Option<(usize, i32)> = None;
        for (simple_index, simple) in SIMPLE.iter().enumerate() {
            if !rest.starts_with(simple) {
                continue;
            }
            let end = at + 1 + simple.len();
            if end < bytes.len() && is_token_char(bytes[end]) {
                continue;
            }
            chip = Some((end, 6 + simple_index as i32));
            break;
        }
        if chip.is_none() {
            for (kind_index, kind) in KINDS.iter().enumerate() {
                let prefix = format!("{kind}:");
                if !rest.starts_with(&prefix) {
                    continue;
                }
                let value_start = at + 1 + prefix.len();
                chip = Some((value_end(bytes, value_start), kind_index as i32));
                break;
            }
        }
        match chip {
            Some((end, code)) => {
                plan.extend([at as i32, end as i32, code]);
                index = end;
            }
            None => index = at + 1,
        }
    }
    plan
}

/// Text after removing a chip span: [result], [""] decline
/// non-ASCII. Mirrors Dart replaceRange then collapsing runs
/// of spaces or tabs and triple newlines.
#[flutter_rust_bridge::frb(sync)]
pub fn reference_remove_chip_plan(text: String, start: i32, end: i32) -> Vec<String> {
    if !text.is_ascii() {
        return vec![String::new()];
    }
    let (start, end) = (start as usize, end as usize);
    if start > end || end > text.len() {
        return vec![String::new()];
    }
    let mut next = String::with_capacity(text.len());
    next.push_str(&text[..start]);
    next.push_str(&text[end..]);
    let mut collapsed = String::with_capacity(next.len());
    let mut run = 0usize;
    for ch in next.chars() {
        if ch == ' ' || ch == '\t' {
            run += 1;
            if run == 1 {
                collapsed.push(ch);
            } else if run == 2 {
                collapsed.pop();
                collapsed.push(' ');
            }
        } else {
            run = 0;
            collapsed.push(ch);
        }
    }
    vec![collapsed.replace("\n\n\n", "\n\n")]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn starter_and_classify() {
        assert_eq!(reference_starter_plan("".into()), vec![0, 1, 2, 3, 4, 5, 6, 7]);
        assert_eq!(reference_starter_plan("FI".into()), vec![0]);
        assert_eq!(reference_starter_plan("d".into()), vec![6]);
        assert_eq!(reference_starter_plan("file:".into()), Vec::<i32>::new());
        assert_eq!(reference_starter_plan("café".into()), vec![-1]);
        assert_eq!(reference_path_word("git".into()), "@git:");
        assert_eq!(reference_path_word("src".into()), "@src");
        assert_eq!(reference_params_plan("s".into(), "".into()), vec![1, 0]);
        assert_eq!(
            reference_classify_plan("@file:src/main.dart".into()),
            vec!["file", "main.dart"]
        );
        assert_eq!(
            reference_classify_plan("@folder:".into()),
            vec!["folder", "@folder:"]
        );
        assert_eq!(
            reference_classify_plan("@file:\"a/b c.txt\"".into()),
            vec!["file", "b c.txt"]
        );
        assert_eq!(
            reference_classify_plan("@diff".into()),
            vec!["simple", "@diff"]
        );
        assert_eq!(reference_classify_plan("@file:é".into()), vec![""]);
    }

    #[test]
    fn chips_and_remove() {
        assert_eq!(
            reference_chips_plan("see @diff and @file:a/b.txt end".into()),
            vec![4, 9, 6, 14, 27, 0]
        );
        assert_eq!(
            reference_chips_plan("@diffx @staged".into()),
            vec![7, 14, 7]
        );
        assert_eq!(
            reference_chips_plan("@file:\"a b\" x".into()),
            vec![0, 11, 0]
        );
        assert_eq!(reference_chips_plan("@file:é".into()), vec![-1]);
        assert_eq!(
            reference_remove_chip_plan("a  @diff  b".into(), 3, 8),
            vec!["a b"]
        );
        assert_eq!(
            reference_remove_chip_plan("a\n\n\n\nb".into(), 1, 1),
            vec!["a\n\n\nb"]
        );
        assert_eq!(
            reference_remove_chip_plan("café".into(), 0, 1),
            vec![""]
        );
    }
}
