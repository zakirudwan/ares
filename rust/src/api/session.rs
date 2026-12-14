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

/// Dart `id is int ? id : int.tryParse(id?.toString() ?? '')`, total:
/// None = Dart null. JSON numbers beyond i64 decode as Dart doubles whose
/// toString never parses as int; bool/null/list/map toString likewise.
fn dart_int(value: Option<&Value>) -> Option<i64> {
    match value {
        Some(Value::Number(n)) => n.as_i64(),
        Some(Value::String(s)) => dart_try_parse_int(s),
        _ => None,
    }
}

/// Dart `int.tryParse`: trims whitespace, optional sign, `0x` hex.
fn dart_try_parse_int(s: &str) -> Option<i64> {
    let t = s.trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}');
    if t.is_empty() {
        return None;
    }
    let (sign, rest) = match t.strip_prefix('-') {
        Some(r) => (-1i128, r),
        None => (1i128, t.strip_prefix('+').unwrap_or(t)),
    };
    if let Some(hex) = rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X")) {
        if hex.is_empty() || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
            return None;
        }
        // Dart hex parses unsigned 64-bit and wraps to signed when
        // positive (0xFFFFFFFFFFFFFFFF -> -1, verified on Dart 3.44);
        // negative magnitudes beyond 2^63 are null.
        let magnitude = u64::from_str_radix(hex, 16).ok()?;
        return if sign > 0 {
            Some(magnitude as i64)
        } else if magnitude <= (1u64 << 63) {
            Some((magnitude as i128 * -1) as i64)
        } else {
            None
        };
    }
    let magnitude: i128 = {
        if rest.is_empty() || !rest.chars().all(|c| c.is_ascii_digit()) {
            return None;
        }
        rest.parse::<i128>().ok()?
    };
    i64::try_from(sign * magnitude).ok()
}

/// Dart `Object.toString()` for JSON values (strings raw, collections
/// bracketed). Exotic double formatting is approximate.
fn dart_to_string(value: &Value) -> String {
    match value {
        Value::Null => "null".into(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                i.to_string()
            } else if let Some(f) = n.as_f64() {
                dart_double_to_string(f)
            } else {
                n.to_string()
            }
        }
        Value::String(s) => s.clone(),
        Value::Array(items) => format!(
            "[{}]",
            items.iter().map(dart_to_string).collect::<Vec<_>>().join(", ")
        ),
        Value::Object(map) => format!(
            "{{{}}}",
            map.iter()
                .map(|(k, v)| format!("{k}: {}", dart_to_string(v)))
                .collect::<Vec<_>>()
                .join(", ")
        ),
    }
}

/// Dart `double.toString()`: exponential outside [1e-6, 1e21), with a
/// signed exponent (`1e+21`, `1.5e-7`); plain shortest form inside,
/// always carrying a decimal point.
fn dart_double_to_string(f: f64) -> String {
    if f == 0.0 {
        return if f.is_sign_negative() { "-0.0".into() } else { "0.0".into() };
    }
    let abs = f.abs();
    if abs >= 1e21 || abs < 1e-6 {
        let text = format!("{f:e}");
        let (mantissa, exponent) = text.split_once('e').unwrap();
        let exponent: i32 = exponent.parse().unwrap_or(0);
        let mantissa = mantissa.trim_end_matches('0').trim_end_matches('.');
        if exponent >= 0 {
            format!("{mantissa}e+{exponent}")
        } else {
            format!("{mantissa}e{exponent}")
        }
    } else {
        let text = format!("{f}");
        if text.contains('.') {
            text
        } else {
            format!("{text}.0")
        }
    }
}

fn dart_trim(s: &str) -> &str {
    s.trim_matches(|c: char| c.is_whitespace() || c == '\u{feff}')
}

/// Dart `_numericFloor`: max non-negative row id, -1 when Dart returns
/// null; a floor beyond the i32 bridge type also yields -1 (safe
/// direction: no response-row proof), so this never declines.
#[flutter_rust_bridge::frb(sync)]
pub fn session_numeric_floor(rows_json: String) -> Option<i32> {
    let rows: Value = serde_json::from_str(&rows_json).ok()?;
    let mut floor: i64 = 0;
    for row in rows.as_array()? {
        let value = dart_int(row.get("id"));
        match value {
            None => return Some(-1),
            Some(v) if v < 0 => return Some(-1),
            Some(v) => floor = floor.max(v),
        }
    }
    Some(i32::try_from(floor).unwrap_or(-1))
}

/// Dart `_displayableResponseRow`. None only for a non-object row, which
/// the typed Dart caller cannot produce.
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
    // Dart: `content?.toString().trim().isNotEmpty ?? false`. Any
    // non-string non-null JSON value stringifies non-empty ("[]", "0").
    let content_ok = match row.get("content") {
        None | Some(Value::Null) => false,
        Some(Value::String(s)) => !dart_trim(s).is_empty(),
        Some(_) => true,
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
    let id = dart_int(row.get("id"));
    Some(
        id.is_some_and(|id| id > i64::from(floor))
            && session_displayable_response_row(row_json)?,
    )
}

/// Dart `_failure` decision: "" = no failure, "error:TEXT", or
/// "status:STATUS:MESSAGE-or-empty" (Dart supplies l10n when empty).
/// None only for a non-object state, which the typed Dart caller cannot
/// produce; non-string fields stringify like Dart `?.toString()`.
#[flutter_rust_bridge::frb(sync)]
pub fn session_failure(state_json: String) -> Option<String> {
    let state: Value = serde_json::from_str(&state_json).ok()?;
    let state = state.as_object()?;
    let text = |key: &str| -> Option<String> {
        match state.get(key) {
            None | Some(Value::Null) => None,
            Some(Value::String(s)) => Some(s.clone()),
            Some(other) => Some(dart_to_string(other)),
        }
    };
    let status = text("status").map(|s| s.to_lowercase());
    let error = text("error").unwrap_or_default();
    let error = dart_trim(&error);
    if !error.is_empty() {
        return Some(format!("error:{error}"));
    }
    if matches!(
        status.as_deref(),
        Some("error" | "failed" | "interrupted" | "cancelled" | "canceled")
    ) {
        let message = text("message");
        return Some(match message {
            Some(m) => format!("status:{}:1:{m}", status.unwrap()),
            None => format!("status:{}:0:", status.unwrap()),
        });
    }
    Some(String::new())
}

/// Dart `ngSafeUploadName`, exact over UTF-16 code units so emoji,
/// non-ASCII stems and a 200-unit cut splitting a surrogate pair all
/// match the Dart original unit for unit.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_safe_upload_name_units(name: Vec<u16>) -> Vec<u16> {
    let base = name
        .rsplit(|u| *u == b'/' as u16)
        .next()
        .unwrap_or(&[]);
    let base = base.rsplit(|u| *u == b'\\' as u16).next().unwrap_or(&[]);
    let mut cleaned: Vec<u16> = base
        .iter()
        .copied()
        .filter(|u| {
            *u >= 0x20
                && *u != 0x7f
                && !matches!(u, 0x3c | 0x3e | 0x3a | 0x22 | 0x7c | 0x3f | 0x2a | 0x24 | 0x25)
        })
        .collect();
    while matches!(cleaned.first(), Some(0x20 | 0x2e)) {
        cleaned.remove(0);
    }
    while matches!(cleaned.last(), Some(0x20 | 0x2e)) {
        cleaned.pop();
    }
    if cleaned.is_empty() {
        cleaned = "attachment".encode_utf16().collect();
    }
    if cleaned.len() > 200 {
        cleaned.truncate(200);
        while matches!(cleaned.last(), Some(0x20 | 0x2e)) {
            cleaned.pop();
        }
    }
    let stem_end = cleaned
        .iter()
        .position(|u| *u == 0x2e)
        .unwrap_or(cleaned.len());
    let stem: Vec<u16> = cleaned[..stem_end]
        .iter()
        .map(|u| {
            if (0x61..=0x7a).contains(u) {
                u - 0x20
            } else {
                *u
            }
        })
        .collect();
    let stem_str: Vec<u8> = stem
        .iter()
        .map(|u| if *u < 0x80 { *u as u8 } else { 0 })
        .collect();
    let device = matches!(stem_str.as_slice(), b"CON" | b"PRN" | b"AUX" | b"NUL")
        || ((stem_str.starts_with(b"COM") || stem_str.starts_with(b"LPT"))
            && stem_str.len() == 4
            && matches!(stem_str[3], b'1'..=b'9'));
    if device {
        cleaned.insert(0, b'_' as u16);
    }
    cleaned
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


/// Dart `_coalesce` winner decision (SessionCore slice): 0 = source wins,
/// 1 = canonical wins, 2 = both emitted independently (Dart throws).
#[flutter_rust_bridge::frb(sync)]
pub fn session_coalesce_winner(
    source_wire_emitted: bool,
    source_active: bool,
    canonical_wire_emitted: bool,
    canonical_active: bool,
) -> i32 {
    let source_on_wire = source_wire_emitted && source_active;
    let canonical_on_wire = canonical_wire_emitted && canonical_active;
    if source_on_wire && canonical_on_wire {
        return 2;
    }
    if source_on_wire || !canonical_active {
        0
    } else {
        1
    }
}

/// Dart `_bind` decision: whether another owner coalesces and whether the
/// binding changed (notify when changed and not coalescing).
/// Output JSON: coalescing, changed, notify.
#[flutter_rust_bridge::frb(sync)]
pub fn session_bind_plan(
    other_exists: bool,
    other_identical: bool,
    stored_unchanged: bool,
) -> String {
    let coalescing = other_exists && !other_identical;
    let changed = !stored_unchanged || !other_identical;
    format!(
        r#"{{"coalescing":{coalescing},"changed":{changed},"notify":{}}}"#,
        changed && !coalescing
    )
}

/// Dart `_restore` marker order plan: emitted first, then newest, then key.
/// Input rows: phase, created_at (epoch ms), key. Output: sorted indexes.
/// Exact ties keep input order (stable sort); Dart List.sort order for
/// exact ties was unspecified. None only for malformed rows the typed
/// Dart caller cannot produce.
#[flutter_rust_bridge::frb(sync)]
pub fn session_restore_order_plan(rows_json: String) -> Option<String> {
    let rows: Value = serde_json::from_str(&rows_json).ok()?;
    let rows = rows.as_array()?;
    let mut indexed: Vec<(usize, i64, i64, String)> = Vec::new();
    for (i, row) in rows.iter().enumerate() {
        let emitted = if row.get("phase").and_then(Value::as_str) == Some("emitted") {
            1
        } else {
            0
        };
        let created = row.get("created_at")?.as_i64()?;
        let key = row.get("key")?.as_str()?.to_string();
        indexed.push((i, emitted, created, key));
    }
    indexed.sort_by(|a, b| {
        b.1.cmp(&a.1)
            .then(b.2.cmp(&a.2))
            .then_with(|| {
                a.3.encode_utf16()
                    .collect::<Vec<u16>>()
                    .cmp(&b.3.encode_utf16().collect::<Vec<u16>>())
            })
    });
    let out: Vec<Value> = indexed.iter().map(|r| Value::from(r.0)).collect();
    Some(Value::Array(out).to_string())
}

/// Dart coalesce settled-id retention: union of loser then winner ids,
/// capped at the newest 32 (insertion order, duplicates keep first slot).
#[flutter_rust_bridge::frb(sync)]
pub fn session_settled_ids_plan(loser_json: String, winner_json: String) -> Option<String> {
    let loser: Value = serde_json::from_str(&loser_json).ok()?;
    let winner: Value = serde_json::from_str(&winner_json).ok()?;
    let mut out: Vec<Value> = Vec::new();
    for id in loser
        .as_array()?
        .iter()
        .chain(winner.as_array()?.iter())
    {
        if !out.contains(id) {
            out.push(id.clone());
        }
    }
    while out.len() > 32 {
        out.remove(0);
    }
    Some(Value::Array(out).to_string())
}

/// Dart `_event` dispatch classification (SessionCore slice): route flags
/// for one StreamEvent type. Dart keeps all state/effects; original Dart
/// classification is the fallback when native is unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn session_event_plan(kind: String) -> String {
    let k = kind.as_str();
    let auxiliary = matches!(k, "notification.show"|"notification.clear"|"background.complete"|"btw.complete"|"review.summary"|"connection.request"|"connection.update");
    let interactive = session_interactive(kind.clone());
    let body = k.starts_with("message.") || k.starts_with("tool.") || k.starts_with("reasoning.");
    serde_json::json!({
        "auxiliary": auxiliary,
        "interactive": interactive,
        "input_update": interactive && !k.ends_with(".request"),
        "clarify_remaining": k == "clarify.remaining",
        "cancel_expire": k == "request.cancel" || k.ends_with(".expire"),
        "subagent": k.starts_with("subagent."),
        "failure": matches!(k, "error"|"turn.error"),
        "terminal": matches!(k, "message.complete"|"turn.end"|"turn.error"|"error"),
        "body": body,
        "reconciling_resume": k == "message.delta" || k.starts_with("tool."),
        "observation": k.starts_with("tool.") || matches!(k, "message.delta"|"message.interim"|"message.complete"),
    }).to_string()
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
        // Former decline shapes now match Dart exactly.
        assert_eq!(
            session_numeric_floor(r#"[{"id":" 0x10 "},{"id":3.0},{"id":true}]"#.into()),
            Some(-1)
        );
        assert_eq!(
            session_numeric_floor(r#"[{"id":" 0x10 "},{"id":"+7"}]"#.into()),
            Some(16)
        );
        assert_eq!(
            session_displayable_response_row(
                r#"{"role":"assistant","content":[{"type":"text"}]}"#.into()
            ),
            Some(true)
        );
        assert_eq!(
            session_failure(r#"{"error":0}"#.into()).as_deref(),
            Some("error:0")
        );
        assert_eq!(
            session_numeric_floor(r#"[{"id":"0xFFFFFFFFFFFFFFFF"}]"#.into()),
            Some(-1)
        );
        assert_eq!(
            session_failure(r#"{"error":1e21}"#.into()).as_deref(),
            Some("error:1e+21")
        );
        assert_eq!(
            session_failure(r#"{"error":0.0000001}"#.into()).as_deref(),
            Some("error:1e-7")
        );
    }

    #[test]
    fn chat_helpers_match_dart() {
        assert_eq!(
            String::from_utf16(&chat_safe_upload_name_units("a/b\\CON.txt".encode_utf16().collect())).unwrap(),
            "_CON.txt"
        );
        assert_eq!(
            String::from_utf16(&chat_safe_upload_name_units("...".encode_utf16().collect())).unwrap(),
            "attachment"
        );
        assert_eq!(chat_cap_stored(Some("hi".into())).as_deref(), Some("hi"));
        assert_eq!(chat_notice_is_long("a\nb".into()), Some(true));
        assert_eq!(chat_notice_is_long("short".into()), Some(false));
    }

    #[test]
    fn session_core_plans_match_dart() {
        assert_eq!(session_coalesce_winner(true, true, true, true), 2);
        assert_eq!(session_coalesce_winner(true, true, false, true), 0);
        assert_eq!(session_coalesce_winner(false, false, false, false), 0);
        assert_eq!(session_coalesce_winner(false, true, false, true), 1);
        assert_eq!(session_bind_plan(false, false, true), r#"{"coalescing":false,"changed":true,"notify":true}"#);
        assert_eq!(session_bind_plan(true, true, true), r#"{"coalescing":false,"changed":false,"notify":false}"#);
        assert_eq!(session_bind_plan(true, false, false), r#"{"coalescing":true,"changed":true,"notify":false}"#);
        let rows = r#"[{"phase":"pending","created_at":5,"key":"b"},{"phase":"emitted","created_at":1,"key":"a"},{"phase":"pending","created_at":9,"key":"c"}]"#;
        assert_eq!(session_restore_order_plan(rows.into()).as_deref(), Some("[1,2,0]"));
        let tie = r#"[{"phase":"pending","created_at":5,"key":"b"},{"phase":"pending","created_at":5,"key":"b"}]"#;
        assert_eq!(session_restore_order_plan(tie.into()).as_deref(), Some("[0,1]"));
        let plan: Value = serde_json::from_str(&session_event_plan("approval.request".into())).unwrap();
        assert_eq!(plan["interactive"], true);
        assert_eq!(plan["input_update"], false);
        let plan: Value = serde_json::from_str(&session_event_plan("message.delta".into())).unwrap();
        assert_eq!(plan["body"], true);
        assert_eq!(plan["terminal"], false);
        let plan: Value = serde_json::from_str(&session_event_plan("notification.show".into())).unwrap();
        assert_eq!(plan["auxiliary"], true);
        assert_eq!(session_settled_ids_plan(r#"["a","b"]"#.into(), r#"["b","c"]"#.into()).as_deref(), Some(r#"["a","b","c"]"#));
    }
}
