//! `MEDIA:/path` candidate extraction, ported from
//! `lib/core/utils/media_tags.dart`.
//!
//! Rust finds and parses every candidate (spans in UTF-16 code units, the
//! offsets Dart strings use); Dart still runs the Markdown grammar over a
//! tagged copy to decide which candidates sit outside code/quotes, so
//! eligibility semantics stay with the renderer's own parser. Dart
//! computes the candidates first and returns them for short or
//! pre-declined shapes; for longer text this port is an exact-oracle
//! check, and a native failure, malformed plan, or mismatch is a
//! fail-loud plan error (`MediaTagsPlanError` throws in Dart) — it
//! does not fall back to the Dart original at that layer, though a
//! caller catching generically may still fall back.

use fancy_regex::Regex;
use std::collections::HashMap;
use std::sync::OnceLock;

const EXTS: &[&str] = &[
    "png", "jpg", "jpeg", "gif", "webp", "bmp", "tiff", "svg", "mp4", "mov", "avi", "mkv",
    "webm", "3gp", "mp3", "m2a", "wav", "ogg", "opus", "m4a", "flac", "pdf", "docx", "doc",
    "odt", "rtf", "txt", "md", "epub", "xlsx", "xls", "ods", "csv", "tsv", "json", "xml",
    "yaml", "yml", "kmz", "kml", "geojson", "gpx", "pptx", "ppt", "odp", "key", "zip", "tar",
    "gz", "tgz", "bz2", "xz", "7z", "rar", "apk", "ipa", "html", "htm",
];

fn ext_alternation() -> String {
    let mut exts: Vec<&str> = EXTS.to_vec();
    exts.push("markdown");
    exts.sort_by_key(|e| std::cmp::Reverse(e.len()));
    exts.join("|")
}

fn media_tag_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        let pattern = format!(
            r#"(?i)MEDIA:\s*(?:`[^`\n]+`|"[^"\n]+"|'[^'\n]+'|(?:~/|/|[A-Za-z]:[/\\])\S+?(?:[^\S\n]+\S+?)*?\.(?:{})(?=[\s`"\'*_,;:)\]}}]|MEDIA:|\z)|[^\s`"]+)"#,
            ext_alternation()
        );
        Regex::new(&pattern).expect("static media pattern")
    })
}

fn complete_ext_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(&format!(r"(?i)\.(?:{})\z", ext_alternation()))
            .expect("static ext pattern")
    })
}

fn is_plausible(value: &str) -> bool {
    if value.contains('/') || value.contains('\\') {
        return true;
    }
    let mut chars = value.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '.' {
            if let Some(&next) = chars.peek() {
                if next != '.' && next != '\n' {
                    return true;
                }
            }
        }
    }
    false
}

fn unquote(value: &str) -> &str {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return trimmed;
    }
    let first = trimmed.chars().next().unwrap();
    let last = trimmed.chars().last().unwrap();
    if trimmed.chars().count() >= 2 && first == last && "\"'`".contains(first) {
        return &trimmed[first.len_utf8()..trimmed.len() - last.len_utf8()];
    }
    if last == '`' || last == '"' {
        return &trimmed[..trimmed.len() - last.len_utf8()];
    }
    trimmed
}

fn split_trailing_punctuation(value: &str) -> (&str, &str) {
    let mut end = value.len();
    while end > 0 {
        let last = value[..end].chars().last().unwrap();
        if !".,;:!?".contains(last) {
            break;
        }
        if !is_plausible(&value[..end - last.len_utf8()]) {
            break;
        }
        end -= last.len_utf8();
    }
    (&value[..end], &value[end..])
}

struct Parsed {
    path: String,
    quoted: bool,
    punctuation: String,
}

fn parse_candidate(raw_match: &str, at_text_end: bool, is_final: bool) -> Option<Parsed> {
    let raw = &raw_match["MEDIA:".len()..];
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let first = trimmed.chars().next().unwrap();
    let last = trimmed.chars().last().unwrap();
    let quoted = trimmed.chars().count() >= 2 && first == last && "\"'`".contains(first);
    if !quoted && "\"'`".contains(first) {
        return None;
    }
    let (path, punctuation) = if quoted {
        (unquote(trimmed), "")
    } else {
        split_trailing_punctuation(unquote(trimmed))
    };
    if !is_final
        && !quoted
        && at_text_end
        && !complete_ext_re().is_match(path).unwrap_or(false)
    {
        return None;
    }
    if !is_plausible(path) {
        return None;
    }
    Some(Parsed {
        path: path.to_string(),
        quoted,
        punctuation: punctuation.to_string(),
    })
}

/// Every `MEDIA:` candidate in [text] as a JSON array of
/// `{start, end, path, quoted, punctuation}` (path null when the candidate
/// is prose). Spans are UTF-16 code-unit offsets for Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn extract_media_candidates(text: String, is_final: bool) -> String {
    // Byte offset -> UTF-16 offset at every char boundary.
    let mut utf16_at: HashMap<usize, usize> = HashMap::new();
    let mut units = 0usize;
    for (byte, ch) in text.char_indices() {
        utf16_at.insert(byte, units);
        units += ch.len_utf16();
    }
    utf16_at.insert(text.len(), units);

    let mut out = Vec::new();
    for found in media_tag_re().find_iter(&text) {
        let Ok(m) = found else { continue };
        let parsed = parse_candidate(m.as_str(), m.end() == text.len(), is_final);
        out.push(serde_json::json!({
            "start": utf16_at[&m.start()],
            "end": utf16_at[&m.end()],
            "path": parsed.as_ref().map(|p| p.path.clone()),
            "quoted": parsed.as_ref().map(|p| p.quoted).unwrap_or(false),
            "punctuation": parsed.as_ref().map(|p| p.punctuation.clone()).unwrap_or_default(),
        }));
    }
    serde_json::Value::Array(out).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn candidates(text: &str, is_final: bool) -> Vec<serde_json::Value> {
        serde_json::from_str(&extract_media_candidates(text.to_string(), is_final)).unwrap()
    }

    #[test]
    fn golden_corpus() {
        // Cases mirror test/media_tags_test.dart.
        let cases: &[(&str, bool, Option<&str>)] = &[
            ("Here you go:\nMEDIA:/home/jon/out.png\nbye", true, Some("/home/jon/out.png")),
            ("MEDIA:/tmp/a.pdf.", true, Some("/tmp/a.pdf")),
            ("MEDIA:...", true, None),
            ("MEDIA:stuff", true, None),
            ("MEDIA:'", false, None),
            ("MEDIA:\"/tmp/my file.png\"", true, Some("/tmp/my file.png")),
            ("MEDIA:'/tmp/stop!.md'", true, Some("/tmp/stop!.md")),
            ("MEDIA:`/tmp/backtick file.png`", true, Some("/tmp/backtick file.png")),
            ("here MEDIA:/home/jon/repo", true, Some("/home/jon/repo")),
            ("MEDIA:C:\\out\\chart.png", true, Some("C:\\out\\chart.png")),
            ("MEDIA:~/docs/note.md", true, Some("~/docs/note.md")),
            ("MEDIA:/tmp/john's.md", true, Some("/tmp/john's.md")),
            ("MEDIA:/tmp/x.PNG", true, Some("/tmp/x.PNG")),
            ("MEDIA:/tmp/script.py", false, None),
            ("MEDIA:'/tmp/script.py'", false, Some("/tmp/script.py")),
        ];
        for (text, is_final, expected) in cases {
            let found = candidates(text, *is_final);
            assert_eq!(found.len(), 1, "{text}");
            assert_eq!(found[0]["path"].as_str(), *expected, "{text}");
        }
    }

    #[test]
    fn spans_are_utf16() {
        let found = candidates("🎉 MEDIA:/a.png", true);
        assert_eq!(found[0]["start"], 3);
        assert_eq!(found[0]["path"], "/a.png");
    }

    #[test]
    fn repeated_candidates_keep_order() {
        let found = candidates("MEDIA:/a.png\nMEDIA:/b.pdf", true);
        assert_eq!(found.len(), 2);
        assert_eq!(found[1]["path"], "/b.pdf");
    }
}
