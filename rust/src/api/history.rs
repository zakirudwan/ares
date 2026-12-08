//! Decode + slimming of stored history rows, ported from
//! `lib/nextgen/data/history_rows.dart` (`ngDecodeHistorySync`).
//!
//! A page of 60 rows can carry megabytes of tool output. The Dart original
//! decodes on a background isolate and returns `List<Map<String, dynamic>>`,
//! which the isolate then deep-copies back. This port returns the slimmed
//! rows as one compact JSON string instead: Rust parses, caps oversized
//! text exactly like Dart (UTF-16 code-unit caps, same keys removed, same
//! tool-call argument preview), serializes, and Dart only decodes the
//! already-slim result. Any error falls back to the Dart isolate path.

use serde_json::{Map, Value};

/// Characters of a tool result, or of a call's arguments, kept per row.
const ROW_TOOL_CHARS: usize = 16_000;
/// Characters of a prompt or reply kept per row.
const ROW_TEXT_CHARS: usize = 200_000;

/// Decodes a `GET /api/sessions/{id}/messages` body into slimmed rows,
/// returned as a compact JSON array string for Dart to `jsonDecode`.
pub fn decode_history_slim(body: Vec<u8>) -> Result<String, String> {
    let text = String::from_utf8_lossy(&body);
    let text = text.trim();
    if text.is_empty() {
        return Ok("[]".to_string());
    }
    let decoded: Value = serde_json::from_str(text).map_err(|e| format!("history JSON: {e}"))?;
    let list = match decoded {
        Value::Object(mut map) => match map.remove("messages") {
            Some(v) if !v.is_null() => v,
            _ => map.remove("data").unwrap_or(Value::Null),
        },
        other => other,
    };
    let rows = match list {
        Value::Array(rows) => rows,
        _ => return Ok("[]".to_string()),
    };
    let out: Vec<Value> = rows.into_iter().filter_map(slim_row).collect();
    Ok(Value::Array(out).to_string())
}

fn slim_row(raw: Value) -> Option<Value> {
    let mut row = match raw {
        Value::Object(map) => map,
        _ => return None,
    };
    let is_tool = matches!(row.get("role"), Some(Value::String(role)) if role == "tool");
    let max = if is_tool {
        ROW_TOOL_CHARS
    } else {
        ROW_TEXT_CHARS
    };
    for key in ["content", "display_content"] {
        if let Some(value) = row.remove(key) {
            row.insert(key.to_string(), cap_content(value, max));
        }
    }
    for key in ["reasoning", "display_reasoning"] {
        if let Some(Value::String(value)) = row.get(key) {
            let capped = cap(value, ROW_TOOL_CHARS);
            row.insert(key.to_string(), Value::String(capped));
        }
    }
    // Reasoning details and other sidecars are not shown in NextGen.
    row.remove("reasoning_details");
    row.remove("codex_reasoning_items");
    if let Some(Value::Array(calls)) = row.remove("tool_calls") {
        let slimmed: Vec<Value> = calls
            .into_iter()
            .filter_map(|call| match call {
                Value::Object(map) => Some(slim_call(map)),
                _ => None,
            })
            .collect();
        row.insert("tool_calls".to_string(), Value::Array(slimmed));
    }
    Some(Value::Object(row))
}

/// Dart `String.length`/`substring` count UTF-16 code units; cap the same
/// way, stopping at a character boundary instead of splitting a surrogate
/// pair (Dart would keep a lone surrogate, which JSON cannot carry back).
fn cap(text: &str, max: usize) -> String {
    let mut units = 0usize;
    for (index, ch) in text.char_indices() {
        units += ch.len_utf16();
        if units > max {
            return format!("{}…", &text[..index]);
        }
    }
    text.to_string()
}

fn cap_content(content: Value, max: usize) -> Value {
    match content {
        Value::String(text) => Value::String(cap(&text, max)),
        Value::Array(parts) => Value::Array(
            parts
                .into_iter()
                .filter_map(|part| match part {
                    Value::String(text) => Some(Value::String(cap(&text, max))),
                    Value::Object(map) => Some(Value::Object(
                        map.into_iter()
                            .map(|(key, value)| {
                                if key == "text" {
                                    if let Value::String(text) = value {
                                        return (key, Value::String(cap(&text, max)));
                                    }
                                    (key, value)
                                } else if key == "image_url" || key == "source" {
                                    // Inline image data is never drawn from history.
                                    (key, Value::String("[image]".to_string()))
                                } else {
                                    (key, value)
                                }
                            })
                            .collect(),
                    )),
                    _ => None,
                })
                .collect(),
        ),
        Value::Object(mut map) => match map.remove("text") {
            Some(Value::String(text)) => {
                let mut out = Map::new();
                out.insert("text".to_string(), Value::String(cap(&text, max)));
                Value::Object(out)
            }
            _ => Value::Object(Map::new()),
        },
        other => other,
    }
}

fn slim_call(mut call: Map<String, Value>) -> Value {
    let args = match call.get("function") {
        Some(Value::Object(function)) => function.get("arguments").cloned(),
        _ => call.get("arguments").cloned(),
    };
    let preview = args_preview(args.as_ref());
    call.insert(
        "ng_args_preview".to_string(),
        preview.map(Value::String).unwrap_or(Value::Null),
    );
    let capped = |value: Option<Value>| match value {
        None | Some(Value::Null) => Value::Null,
        Some(Value::String(text)) => Value::String(cap(&text, ROW_TOOL_CHARS)),
        Some(value) => Value::String(cap(&value.to_string(), ROW_TOOL_CHARS)),
    };
    if let Some(Value::Object(mut function)) = call.remove("function") {
        let arguments = capped(function.remove("arguments"));
        function.insert("arguments".to_string(), arguments);
        call.insert("function".to_string(), Value::Object(function));
    } else if call.contains_key("arguments") {
        let arguments = capped(call.remove("arguments"));
        call.insert("arguments".to_string(), arguments);
    }
    Value::Object(call)
}

/// One line describing a tool call's arguments: its command, path, URL…
fn args_preview(args: Option<&Value>) -> Option<String> {
    let decoded;
    let value = match args {
        Some(Value::String(text)) => match serde_json::from_str::<Value>(text) {
            Ok(parsed) => {
                decoded = parsed;
                &decoded
            }
            Err(_) => return first_line(text),
        },
        Some(value) => value,
        None => return None,
    };
    if let Value::Object(map) = value {
        for key in [
            "command",
            "path",
            "file_path",
            "url",
            "query",
            "pattern",
            "goal",
            "name",
        ] {
            if let Some(Value::String(text)) = map.get(key) {
                if !text.trim().is_empty() {
                    return first_line(text);
                }
            }
        }
    }
    None
}

fn first_line(text: &str) -> Option<String> {
    let trimmed = text.trim_start();
    let line = trimmed.split('\n').next().unwrap_or("").trim();
    if line.is_empty() {
        return None;
    }
    let units: usize = line.chars().map(char::len_utf16).sum();
    if units > 140 {
        Some(cap(line, 140))
    } else {
        Some(line.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode(body: &str) -> Value {
        serde_json::from_str(&decode_history_slim(body.as_bytes().to_vec()).unwrap()).unwrap()
    }

    #[test]
    fn empty_and_non_list_bodies() {
        assert_eq!(decode(""), serde_json::json!([]));
        assert_eq!(decode("  "), serde_json::json!([]));
        assert_eq!(decode("{}"), serde_json::json!([]));
        assert_eq!(
            decode("{\"messages\": null, \"data\": []}"),
            serde_json::json!([])
        );
        assert!(decode_history_slim(b"not json".to_vec()).is_err());
    }

    #[test]
    fn caps_tool_content_and_drops_sidecars() {
        let body = serde_json::json!({"messages": [{
            "role": "tool",
            "content": "x".repeat(20_000),
            "reasoning": "y".repeat(20_000),
            "reasoning_details": [{"big": true}],
            "codex_reasoning_items": [1],
        }]})
        .to_string();
        let rows = decode(&body);
        let row = &rows[0];
        assert_eq!(row["content"].as_str().unwrap().chars().count(), 16_001);
        assert_eq!(row["reasoning"].as_str().unwrap().chars().count(), 16_001);
        assert!(row.get("reasoning_details").is_none());
        assert!(row.get("codex_reasoning_items").is_none());
    }

    #[test]
    fn content_parts_and_image_placeholders() {
        let rows = decode(
            r#"[{"role":"user","content":[{"type":"text","text":"hi"},{"type":"image_url","image_url":{"url":"data:..." }},"plain",42]}]"#,
        );
        assert_eq!(
            rows[0]["content"],
            serde_json::json!([
                {"type": "text", "text": "hi"},
                {"type": "image_url", "image_url": "[image]"},
                "plain",
            ])
        );
    }

    #[test]
    fn tool_call_preview_and_capped_arguments() {
        let args = serde_json::json!({"command": "ls -la\nsecond line"}).to_string();
        let body = serde_json::json!([{
            "role": "assistant",
            "tool_calls": [{"id": "1", "function": {"name": "bash", "arguments": args}}],
        }])
        .to_string();
        let rows = decode(&body);
        assert_eq!(rows[0]["tool_calls"][0]["ng_args_preview"], "ls -la");
    }

    #[test]
    fn non_object_rows_are_skipped() {
        let rows = decode(r#"[1, "x", {"role": "user", "content": "hi"}]"#);
        assert_eq!(rows.as_array().unwrap().len(), 1);
    }
}
