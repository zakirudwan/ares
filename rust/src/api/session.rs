//! Pure helpers from `normal_gateway_application_session.dart` and
//! `chat_controller.dart`. Stateful session/controller stays Dart.
use serde_json::Value;

/// Dart `_interactive`.
#[flutter_rust_bridge::frb(sync)]
pub fn session_interactive(kind: String) -> bool {
    matches!(
        kind.as_str(),
        "approval.request"
            | "setup_beat.request"
            | "clarify.request"
            | "clarify.remaining"
            | "sudo.request"
            | "secret.request"
            | "sudo.expire"
            | "secret.expire"
            | "request.cancel"
    )
}

fn dart_int(value: Option<&Value>) -> Option<Option<i64>> {
    // Outer None = Dart fallback (tryParse quirks), inner None = null.
    match value {
        Some(Value::Number(n)) if n.is_i64() => Some(Some(n.as_i64().unwrap())),
        Some(Value::String(s)) => {
            let t = s.as_str();
            if t.is_empty()
                || t.trim() != t
                || t.starts_with("0x")
                || t.starts_with("+0x")
                || t.starts_with("-0x")
            {
                return None;
            }
            Some(t.parse::<i64>().ok())
        }
        _ => None,
    }
}

/// Dart `_numericFloor`: max non-negative row id, -1 when Dart returns null,
/// None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn session_numeric_floor(rows_json: String) -> Option<i32> {
    let rows: Value = serde_json::from_str(&rows_json).ok()?;
    let mut floor: i64 = 0;
    for row in rows.as_array()? {
        let value = dart_int(row.get("id"))?;
        match value {
            None => return Some(-1),
            Some(v) if v < 0 => return Some(-1),
            Some(v) => floor = floor.max(v),
        }
    }
    i32::try_from(floor).ok()
}

/// Dart `_displayableResponseRow`. None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn session_displayable_response_row(row_json: String) -> Option<bool> {
    let row: Value = serde_json::from_str(&row_json).ok()?;
    let row = row.as_object()?;
    let role_ok = matches!(
        row.get("role").and_then(Value::as_str),
        Some("assistant" | "agent")
    );
    let tool_calls_ok = match row.get("tool_calls") {
        None | Some(Value::Null) => true,
        Some(Value::Array(items)) => items.is_empty(),
        Some(_) => false,
    };
    let content_ok = match row.get("content") {
        None | Some(Value::Null) => false,
        Some(Value::String(s)) => {
            if s.chars().next().is_some_and(|c| !c.is_ascii())
                || s.chars().next_back().is_some_and(|c| !c.is_ascii())
            {
                return None;
            }
            !s.trim_matches(|c: char| c.is_ascii_whitespace()).is_empty()
        }
        Some(_) => return None,
    };
    Some(
        role_ok
            && tool_calls_ok
            && matches!(row.get("tool_call_id"), None | Some(Value::Null))
            && row.get("_gateway_interim") != Some(&Value::Bool(true))
            && row.get("interim") != Some(&Value::Bool(true))
            && row.get("is_interim") != Some(&Value::Bool(true))
            && row.get("finish_reason").and_then(Value::as_str) != Some("tool_calls")
            && content_ok,
    )
}

/// Dart `_responseRow`.
#[flutter_rust_bridge::frb(sync)]
pub fn session_response_row(row_json: String, floor: i32) -> Option<bool> {
    let row: Value = serde_json::from_str(&row_json).ok()?;
    let id = dart_int(row.get("id"))?;
    Some(
        id.is_some_and(|id| id > i64::from(floor))
            && session_displayable_response_row(row_json)?,
    )
}

/// Dart `_failure` decision: "" = no failure, "error:<text>", or
/// "status:<status>:<message-or-empty>" (Dart supplies l10n when empty).
/// None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn session_failure(state_json: String) -> Option<String> {
    let state: Value = serde_json::from_str(&state_json).ok()?;
    let state = state.as_object()?;
    let text = |key: &str| -> Option<Option<String>> {
        match state.get(key) {
            None | Some(Value::Null) => Some(None),
            Some(Value::String(s)) => Some(Some(s.clone())),
            Some(_) => None,
        }
    };
    let status = text("status")?.map(|s| s.to_lowercase());
    let error = text("error")?.unwrap_or_default();
    if error.chars().next().is_some_and(|c| !c.is_ascii())
        || error.chars().next_back().is_some_and(|c| !c.is_ascii())
    {
        return None;
    }
    let error = error.trim_matches(|c: char| c.is_ascii_whitespace());
    if !error.is_empty() {
        return Some(format!("error:{error}"));
    }
    if matches!(
        status.as_deref(),
        Some("error" | "failed" | "interrupted" | "cancelled" | "canceled")
    ) {
        let message = text("message")?;
        return Some(match message {
            Some(m) => format!("status:{}:1:{m}", status.unwrap()),
            None => format!("status:{}:0:", status.unwrap()),
        });
    }
    Some(String::new())
}

/// Dart `ngSafeUploadName`. None = Dart fallback (non-BMP / non-ASCII stem).
#[flutter_rust_bridge::frb(sync)]
pub fn chat_safe_upload_name(name: String) -> Option<String> {
    if name.chars().any(|c| (c as u32) > 0xFFFF) {
        return None;
    }
    let base = name.rsplit('/').next().unwrap_or("");
    let base = base.rsplit('\\').next().unwrap_or("");
    let mut cleaned: String = base
        .chars()
        .filter(|c| {
            let unit = *c as u32;
            unit >= 0x20 && unit != 0x7f && !"<>:\"|?*$%".contains(*c)
        })
        .collect();
    cleaned = cleaned
        .trim_matches(|c| c == ' ' || c == '.')
        .to_string();
    if cleaned.is_empty() {
        cleaned = "attachment".into();
    }
    if cleaned.encode_utf16().count() > 200 {
        cleaned = cleaned.chars().take(200).collect();
        cleaned = cleaned.trim_end_matches(|c| c == ' ' || c == '.').to_string();
    }
    let stem = cleaned.split('.').next().unwrap_or("");
    if !stem.is_ascii() {
        return None;
    }
    let stem_upper = stem.to_ascii_uppercase();
    let device = matches!(stem_upper.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || ((stem_upper.starts_with("COM") || stem_upper.starts_with("LPT"))
            && stem_upper.len() == 4
            && matches!(stem_upper.as_bytes()[3], b'1'..=b'9'));
    Some(if device {
        format!("_{cleaned}")
    } else {
        cleaned
    })
}

/// Dart `ngCapStored` (16000 UTF-16 units). None = Dart fallback when the
/// cut would split a surrogate pair.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_cap_stored(text: Option<String>) -> Option<String> {
    let text = text?;
    if text.encode_utf16().count() <= 16000 {
        return Some(text);
    }
    let mut units = 0usize;
    let mut end = 0usize;
    for (i, c) in text.char_indices() {
        let w = c.len_utf16();
        if units + w > 16000 {
            if w == 2 && units + 1 == 16000 {
                return None;
            }
            break;
        }
        units += w;
        end = i + c.len_utf8();
    }
    Some(format!("{}…", &text[..end]))
}

/// Dart `ngNoticeIsLong`. None = Dart fallback (non-ASCII edge trim).
#[flutter_rust_bridge::frb(sync)]
pub fn chat_notice_is_long(text: String) -> Option<bool> {
    if text.encode_utf16().count() > 160 {
        return Some(true);
    }
    if text.chars().next().is_some_and(|c| !c.is_ascii())
        || text.chars().next_back().is_some_and(|c| !c.is_ascii())
    {
        return None;
    }
    Some(
        text.trim_matches(|c: char| c.is_ascii_whitespace())
            .contains('\n'),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn session_helpers_match_dart() {
        assert!(session_interactive("approval.request".into()));
        assert!(!session_interactive("message.delta".into()));
        assert_eq!(
            session_numeric_floor(r#"[{"id":3},{"id":"7"}]"#.into()),
            Some(7)
        );
        assert_eq!(session_numeric_floor(r#"[{"id":-1}]"#.into()), Some(-1));
        assert_eq!(
            session_displayable_response_row(
                r#"{"role":"assistant","content":"hi"}"#.into()
            ),
            Some(true)
        );
        assert_eq!(
            session_displayable_response_row(
                r#"{"role":"assistant","content":"hi","interim":true}"#.into()
            ),
            Some(false)
        );
        assert_eq!(
            session_failure(r#"{"status":"failed","message":"boom"}"#.into())
                .as_deref(),
            Some("status:failed:1:boom")
        );
        assert_eq!(
            session_failure(r#"{"error":"  bad  "}"#.into()).as_deref(),
            Some("error:bad")
        );
        assert_eq!(
            session_failure(r#"{"status":"ok"}"#.into()).as_deref(),
            Some("")
        );
    }

    #[test]
    fn chat_helpers_match_dart() {
        assert_eq!(
            chat_safe_upload_name("a/b\\CON.txt".into()).as_deref(),
            Some("_CON.txt")
        );
        assert_eq!(
            chat_safe_upload_name("...".into()).as_deref(),
            Some("attachment")
        );
        assert_eq!(chat_cap_stored(Some("hi".into())).as_deref(), Some("hi"));
        assert_eq!(chat_notice_is_long("a\nb".into()), Some(true));
        assert_eq!(chat_notice_is_long("short".into()), Some(false));
    }
}
