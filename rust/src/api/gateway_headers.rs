//! Operator-supplied per-gateway header validation.
//!
//! Dart keeps the header maps, localised issue text and the
//! original logic as fallback. Non-ASCII text declines so Dart
//! Unicode trim and lowercase stay exact.

const FORBIDDEN: [&str; 13] = [
    "authorization",
    "connection",
    "content-length",
    "content-type",
    "cookie",
    "host",
    "origin",
    "referer",
    "te",
    "trailer",
    "transfer-encoding",
    "upgrade",
    "x-hermes-session-token",
];

fn trim_ascii(value: &str) -> &str {
    value.trim_matches(|c| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.bytes().all(|b| {
            b.is_ascii_alphanumeric()
                || matches!(
                    b,
                    b'!' | b'#'
                        | b'$'
                        | b'%'
                        | b'&'
                        | b'\''
                        | b'*'
                        | b'+'
                        | b'-'
                        | b'.'
                        | b'^'
                        | b'_'
                        | b'`'
                        | b'|'
                        | b'~'
                )
        })
}

fn sanitize(value: &str) -> String {
    let stripped: String = value.chars().filter(|c| *c != '\r' && *c != '\n').collect();
    trim_ascii(&stripped).to_string()
}

/// Sanitized header value: [value], or [] to decline
/// non-ASCII input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn sanitize_header_value_plan(value: String) -> Vec<String> {
    if !value.is_ascii() {
        return Vec::new();
    }
    vec![sanitize(&value)]
}

/// Normalized headers as flattened [name, value, ...] pairs in
/// Dart map insertion order (later duplicate wins, first
/// position kept). ["-1"] declines ragged or non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn normalize_headers_plan(names: Vec<String>, values: Vec<String>) -> Vec<String> {
    if names.len() != values.len()
        || names.iter().chain(values.iter()).any(|s| !s.is_ascii())
    {
        return vec!["-1".to_string()];
    }
    let mut out: Vec<(String, String)> = Vec::new();
    for (raw_name, raw_value) in names.iter().zip(values.iter()) {
        let name = trim_ascii(raw_name);
        if name.is_empty() || !valid_name(name) {
            continue;
        }
        if FORBIDDEN.contains(&name.to_ascii_lowercase().as_str()) {
            continue;
        }
        let value = sanitize(raw_value);
        if value.is_empty() {
            continue;
        }
        match out.iter_mut().find(|(existing, _)| existing == name) {
            Some(slot) => slot.1 = value,
            None => out.push((name.to_string(), value)),
        }
    }
    out.into_iter().flat_map(|(name, value)| [name, value]).collect()
}

/// Parsed "Name: Value" block, flattened: ["-1"] declines
/// non-ASCII; otherwise "H" name value per kept header, then
/// "I" kind_code line name per dropped line. Kind codes follow
/// the Dart enum order: 0 format, 1 missingName, 2 invalidName,
/// 3 reserved, 4 emptyValue.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_headers_block_plan(text: String) -> Vec<String> {
    if !text.is_ascii() {
        return vec!["-1".to_string()];
    }
    let mut headers: Vec<(String, String)> = Vec::new();
    let mut issues: Vec<String> = Vec::new();
    for (index, raw) in text.split('\n').enumerate() {
        let line = (index + 1).to_string();
        let trimmed = trim_ascii(raw);
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let Some(colon) = raw.find(':') else {
            issues.extend(["I".into(), "0".into(), line, String::new()]);
            continue;
        };
        let name = trim_ascii(&raw[..colon]);
        let value = trim_ascii(&raw[colon + 1..]);
        if name.is_empty() {
            issues.extend(["I".into(), "1".into(), line, String::new()]);
            continue;
        }
        if !valid_name(name) {
            issues.extend(["I".into(), "2".into(), line, name.to_string()]);
            continue;
        }
        if FORBIDDEN.contains(&name.to_ascii_lowercase().as_str()) {
            issues.extend(["I".into(), "3".into(), line, name.to_string()]);
            continue;
        }
        let sanitized = sanitize(value);
        if sanitized.is_empty() {
            issues.extend(["I".into(), "4".into(), line, String::new()]);
            continue;
        }
        match headers.iter_mut().find(|(existing, _)| existing == name) {
            Some(slot) => slot.1 = sanitized,
            None => headers.push((name.to_string(), sanitized)),
        }
    }
    let mut out = Vec::new();
    for (name, value) in headers {
        out.extend(["H".to_string(), name, value]);
    }
    out.extend(issues);
    out
}

/// Serialized "Name: Value" block: [block], or [] to decline
/// ragged input.
#[flutter_rust_bridge::frb(sync)]
pub fn headers_block_plan(names: Vec<String>, values: Vec<String>) -> Vec<String> {
    if names.len() != values.len() {
        return Vec::new();
    }
    let lines: Vec<String> = names
        .iter()
        .zip(values.iter())
        .map(|(name, value)| format!("{name}: {value}"))
        .collect();
    vec![lines.join("\n")]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_and_normalize() {
        assert_eq!(sanitize_header_value_plan(" a\r\nb ".into()), vec!["ab"]);
        assert!(sanitize_header_value_plan("caf\u{e9}".into()).is_empty());
        let plan = normalize_headers_plan(
            vec![
                " X-Test ".into(),
                "Host".into(),
                "bad name".into(),
                "X-Test".into(),
                "X-Empty".into(),
            ],
            vec!["1".into(), "evil".into(), "2".into(), "3".into(), " \r\n".into()],
        );
        assert_eq!(plan, vec!["X-Test", "3"]);
        assert_eq!(
            normalize_headers_plan(vec!["A".into()], Vec::new()),
            vec!["-1"]
        );
    }

    #[test]
    fn parse_block_and_serialize() {
        let plan = parse_headers_block_plan(
            "# note\nX-A: 1\nnope\n: v\nbad name: v\nCookie: v\nX-B:\nX-A: 2\n".into(),
        );
        assert_eq!(
            plan,
            vec![
                "H", "X-A", "2", //
                "I", "0", "3", "", //
                "I", "1", "4", "", //
                "I", "2", "5", "bad name", //
                "I", "3", "6", "Cookie", //
                "I", "4", "7", "",
            ]
        );
        assert_eq!(
            parse_headers_block_plan("X-A: caf\u{e9}".into()),
            vec!["-1"]
        );
        assert_eq!(
            headers_block_plan(vec!["A".into(), "B".into()], vec!["1".into(), "2".into()]),
            vec!["A: 1\nB: 2"]
        );
        assert!(headers_block_plan(vec!["A".into()], Vec::new()).is_empty());
    }
}
