//! `hermes://` deep-link parsing, ported from
//! `lib/core/services/hermes_deeplink.dart` (`parseHermesDeepLink` and
//! `appendComposerPrefill`).
//!
//! Same allowlists, same validation, same rejection (`ignore`) for anything
//! unrecognized. The result returns as JSON; Dart rebuilds its
//! `HermesDeepLink` and keeps the original parser as fallback when the
//! native library is unavailable. Launching/navigation stays Dart.

use serde_json::{json, Map, Value};

const KNOWN_SETTINGS_TABS: &[&str] = &[
    "general",
    "language",
    "chat",
    "sessions",
    "voice",
    "device",
    "desktop",
    "connections",
    "models",
    "privacy",
    "security",
    "backup",
    "about",
    "help",
    "advanced",
    "appearance",
    "gateway",
    "notifications",
    "shortcuts",
    "connection",
];

const KNOWN_OPEN_PARAMS: &[&str] = &["prefill", "session", "archived", "pinned"];

fn ignore() -> String {
    json!({"kind": "ignore"}).to_string()
}

/// `^[a-z0-9][a-z0-9-]{0,63}$`
fn is_route_component(segment: &str) -> bool {
    let bytes = segment.as_bytes();
    if bytes.is_empty() || bytes.len() > 64 {
        return false;
    }
    if !(bytes[0].is_ascii_lowercase() || bytes[0].is_ascii_digit()) {
        return false;
    }
    bytes[1..]
        .iter()
        .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || *b == b'-')
}

/// `^[A-Za-z0-9._-]{1,128}$`
fn is_id(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 128
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
}

/// `^[A-Za-z0-9._/@:-]{1,160}$` plus the Dart traversal/scheme guards.
fn is_valid_install_id(value: Option<&str>) -> bool {
    let Some(value) = value else { return false };
    if value.is_empty() || value != value.trim() {
        return false;
    }
    if value.contains("..") || value.contains("://") || value.contains('\\') {
        return false;
    }
    value.len() <= 160
        && value.bytes().all(|b| {
            b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'/' | b'@' | b':' | b'-')
        })
}

fn safe_path(path: &str) -> Option<String> {
    if path.is_empty() || path.chars().count() > 256 {
        return None;
    }
    if path.starts_with('/') && !path.contains("//") {
        let mut parts: Vec<&str> = Vec::new();
        for segment in path.split('/').filter(|s| !s.is_empty()) {
            if !is_route_component(segment) {
                return None;
            }
            parts.push(segment);
        }
        if parts.is_empty() {
            return None;
        }
        let joined = parts.join("/");
        if joined.contains("..") {
            return None;
        }
        return Some(format!("/{joined}"));
    }
    None
}

/// Dart `_sanitizePrefill`: strip control chars except newline/tab, trim,
/// bound to 4000 UTF-16 code units.
fn sanitize_prefill(text: Option<&str>) -> Option<String> {
    let text = text?;
    let stripped: String = text
        .chars()
        .filter(|c| {
            let n = *c as u32;
            !(n <= 0x08 || n == 0x0B || n == 0x0C || (0x0E..=0x1F).contains(&n) || n == 0x7F)
        })
        .collect();
    let trimmed = stripped.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.encode_utf16().count() > 4000 {
        let mut units = 0usize;
        let mut out = String::new();
        for c in trimmed.chars() {
            let len = c.len_utf16();
            if units + len > 4000 {
                break;
            }
            units += len;
            out.push(c);
        }
        return Some(out);
    }
    Some(trimmed.to_string())
}

/// Dart `Uri.decodeQueryComponent`: `+` is a space, `%XX` bytes decode as
/// UTF-8; malformed escapes or invalid UTF-8 are errors.
fn decode_query_component(input: &str) -> Option<String> {
    let bytes = input.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' => {
                if i + 2 >= bytes.len() {
                    return None;
                }
                let hi = (bytes[i + 1] as char).to_digit(16)?;
                let lo = (bytes[i + 2] as char).to_digit(16)?;
                out.push((hi * 16 + lo) as u8);
                i += 3;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn query_params(query: &str) -> Option<Map<String, Value>> {
    let mut params = Map::new();
    if query.is_empty() {
        return Some(params);
    }
    for pair in query.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (key, value) = match pair.find('=') {
            Some(eq) => (&pair[..eq], &pair[eq + 1..]),
            None => (pair, ""),
        };
        if key.is_empty() {
            continue;
        }
        params.insert(
            decode_query_component(key)?,
            Value::String(decode_query_component(value)?),
        );
    }
    Some(params)
}

fn param<'a>(params: &'a Map<String, Value>, key: &str) -> Option<&'a str> {
    params.get(key).and_then(Value::as_str)
}

/// Parse and validate a `hermes://` URL exactly like the Dart original.
/// Returns JSON `{kind, path, prefill, params, sessionId, installTarget,
/// installId}`; `kind: "ignore"` means rejected, never act on it.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_hermes_deep_link(raw: Option<String>) -> String {
    let Some(raw) = raw else { return ignore() };
    let text = raw.trim();
    if text.is_empty() {
        return ignore();
    }
    // Scheme: ^([a-zA-Z][a-zA-Z0-9+.-]*)://
    let Some(scheme_end) = text.find("://") else {
        return ignore();
    };
    let scheme = &text[..scheme_end];
    let mut scheme_chars = scheme.chars();
    let scheme_ok = scheme_chars
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic())
        && scheme_chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-'));
    if !scheme_ok || scheme.to_lowercase() != "hermes" {
        return ignore();
    }
    let after_scheme = &text[scheme_end + 3..];
    let slash_index = after_scheme.find('/');
    let host_part = match slash_index {
        Some(i) => &after_scheme[..i],
        None => after_scheme,
    }
    .split('?')
    .next()
    .unwrap_or("")
    .to_lowercase();
    let raw_path = match slash_index {
        Some(i) => &after_scheme[i + 1..],
        None => "",
    }
    .split('?')
    .next()
    .unwrap_or("");
    let normalized_path = if raw_path.starts_with('/') {
        raw_path.to_string()
    } else {
        format!("/{raw_path}")
    };
    let query = match after_scheme.find('?') {
        Some(i) => &after_scheme[i + 1..],
        None => "",
    };

    if host_part == "launch" {
        return json!({"kind": "launch"}).to_string();
    }

    if host_part == "open" {
        let Some(params) = query_params(query) else {
            return ignore();
        };
        let prefill = sanitize_prefill(param(&params, "prefill"));
        if let Some(session) = param(&params, "session") {
            if !is_id(session) {
                return ignore();
            }
        }
        let Some(path) = safe_path(&normalized_path) else {
            return ignore();
        };
        let mut allowlisted = Map::new();
        for (key, value) in &params {
            if KNOWN_OPEN_PARAMS.contains(&key.as_str()) {
                allowlisted.insert(key.clone(), value.clone());
            }
        }
        return json!({
            "kind": "open",
            "path": path,
            "prefill": prefill,
            "params": allowlisted,
        })
        .to_string();
    }

    if host_part == "settings" || host_part == "settings/" {
        let Some(params) = query_params(query) else {
            return ignore();
        };
        let tab = if !raw_path.is_empty() {
            Some(raw_path)
        } else {
            param(&params, "tab")
        };
        let Some(tab) = tab.filter(|t| !t.is_empty()) else {
            return ignore();
        };
        if !KNOWN_SETTINGS_TABS.contains(&tab) {
            return ignore();
        }
        return json!({"kind": "settings", "path": format!("/settings/{tab}")}).to_string();
    }

    if host_part == "session" || host_part == "chat" {
        let id = raw_path
            .split('/')
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join("/");
        if !is_id(&id) {
            return ignore();
        }
        let Some(params) = query_params(query) else {
            return ignore();
        };
        let prefill = sanitize_prefill(param(&params, "prefill"));
        return json!({"kind": "session", "sessionId": id, "prefill": prefill}).to_string();
    }

    if host_part == "skill" || host_part == "plugin" || host_part == "mcp" {
        let segments: Vec<&str> = raw_path.split('/').filter(|s| !s.is_empty()).collect();
        if segments.len() != 1 || segments[0] != "install" {
            return ignore();
        }
        let Some(params) = query_params(query) else {
            return ignore();
        };
        let id = match host_part.as_str() {
            "skill" => param(&params, "identifier"),
            "plugin" => param(&params, "catalog")
                .or_else(|| param(&params, "repo"))
                .or_else(|| param(&params, "identifier")),
            "mcp" => param(&params, "name"),
            _ => None,
        };
        if !is_valid_install_id(id) {
            return ignore();
        }
        return json!({
            "kind": "install",
            "installTarget": host_part,
            "installId": id,
        })
        .to_string();
    }

    ignore()
}

/// Dart `appendComposerPrefill`, unchanged semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn append_composer_prefill(draft: String, prefill: String) -> String {
    if draft.trim().is_empty() {
        return prefill;
    }
    let addition = prefill.trim();
    if addition.is_empty() || draft.trim_end().ends_with(addition) {
        return draft;
    }
    format!("{}\n\n{}", draft.trim_end(), prefill)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn kind(raw: &str) -> Value {
        serde_json::from_str(&parse_hermes_deep_link(Some(raw.to_string()))).unwrap()
    }

    #[test]
    fn launch_and_rejections() {
        assert_eq!(kind("hermes://launch")["kind"], "launch");
        assert_eq!(kind("hermes://launch/anything?x=1")["kind"], "launch");
        assert_eq!(kind("https://launch")["kind"], "ignore");
        assert_eq!(kind("hermes://nope")["kind"], "ignore");
        assert_eq!(kind("")["kind"], "ignore");
        assert_eq!(kind("not a url")["kind"], "ignore");
    }

    #[test]
    fn open_settings_session_install() {
        let open = kind("hermes://open/chat/main?prefill=hi+there&evil=1&archived=true");
        assert_eq!(open["kind"], "open");
        assert_eq!(open["path"], "/chat/main");
        assert_eq!(open["prefill"], "hi there");
        assert!(open["params"].get("evil").is_none());
        assert_eq!(open["params"]["archived"], "true");
        assert_eq!(kind("hermes://open/../etc")["kind"], "ignore");
        assert_eq!(kind("hermes://open/chat?session=bad%20id")["kind"], "ignore");

        let settings = kind("hermes://settings/appearance");
        assert_eq!(settings["path"], "/settings/appearance");
        assert_eq!(kind("hermes://settings?tab=voice")["kind"], "settings");
        assert_eq!(kind("hermes://settings/nope")["kind"], "ignore");

        let session = kind("hermes://session/abc-123?prefill=%41%42");
        assert_eq!(session["sessionId"], "abc-123");
        assert_eq!(session["prefill"], "AB");
        assert_eq!(kind("hermes://chat/a/b")["kind"], "ignore");

        let install = kind("hermes://skill/install?identifier=owner/repo@1.0");
        assert_eq!(install["installTarget"], "skill");
        assert_eq!(install["installId"], "owner/repo@1.0");
        assert_eq!(
            kind("hermes://plugin/install?repo=..%2Fevil")["kind"],
            "ignore"
        );
        assert_eq!(kind("hermes://mcp/install?name=ok_name")["kind"], "install");
        assert_eq!(kind("hermes://skill/other?identifier=x")["kind"], "ignore");
    }

    #[test]
    fn malformed_query_and_prefill_sanitize() {
        assert_eq!(kind("hermes://open/chat?prefill=%zz")["kind"], "ignore");
        assert_eq!(kind("hermes://open/chat?prefill=%ff")["kind"], "ignore");
        let open = kind("hermes://open/chat?prefill=a%01b%0Ac");
        assert_eq!(open["prefill"], "ab\nc");
    }

    #[test]
    fn append_prefill() {
        assert_eq!(append_composer_prefill("".into(), "hi".into()), "hi");
        assert_eq!(
            append_composer_prefill("draft ".into(), "hi".into()),
            "draft\n\nhi"
        );
        assert_eq!(
            append_composer_prefill("draft\n\nhi".into(), "hi".into()),
            "draft\n\nhi"
        );
        assert_eq!(append_composer_prefill("draft".into(), " ".into()), "draft");
    }
}
