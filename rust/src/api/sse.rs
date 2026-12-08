//! Batch decode of gateway SSE frames, ported from
//! `GatewayChatClient._decodeSseFrame` in
//! `lib/core/services/connection_manager.dart`.
//!
//! The Dart original decodes one frame per streaming chunk callback, so a
//! chunk carrying many token frames pays a `jsonDecode` plus map walks per
//! token on the UI isolate. This port takes every complete frame found in
//! one chunk and decodes them in a single FFI call (never per token),
//! returning the decoded frames as one compact JSON array string for Dart
//! to `jsonDecode`. Frame semantics — error authority, `[DONE]`, Hermes
//! partial/failed annotations, tool-progress/status/approval events,
//! finish-reason and malformed-shape errors — mirror the Dart original
//! exactly, including its error message strings. Any failure falls back
//! to the Dart decoder frame by frame.

use serde_json::{Map, Value};

/// Decodes a batch of complete SSE frames (without their blank-line
/// delimiters) into a compact JSON array string, one object per frame:
/// `{token, reasoning, toolProgress, status, approval, error,
/// successfulFinish, hasToolCalls, done}` with absent fields omitted.
#[flutter_rust_bridge::frb(sync)]
pub fn decode_sse_frames(frames: Vec<String>) -> String {
    let decoded: Vec<Value> = frames.iter().map(|frame| decode_frame(frame)).collect();
    Value::Array(decoded).to_string()
}

fn frame_json(fields: Vec<(&str, Value)>) -> Value {
    let mut map = Map::new();
    for (key, value) in fields {
        if !value.is_null() {
            map.insert(key.to_string(), value);
        }
    }
    Value::Object(map)
}

fn error_frame(message: String) -> Value {
    frame_json(vec![("error", Value::String(message))])
}

fn decode_frame(frame: &str) -> Value {
    let mut event_type = String::new();
    let mut data_lines: Vec<&str> = Vec::new();
    for raw_line in frame.split('\n') {
        let line = raw_line.strip_suffix('\r').unwrap_or(raw_line);
        if let Some(rest) = line.strip_prefix("event:") {
            event_type = rest.trim().to_string();
        } else if let Some(rest) = line.strip_prefix("data:") {
            data_lines.push(rest.trim_start());
        }
    }
    let data = data_lines.join("\n");
    let data = data.trim();
    // event:error is authoritative even without JSON/data (or with [DONE]).
    if event_type == "error" {
        let payload = match serde_json::from_str::<Value>(data) {
            Ok(value) => value,
            Err(_) => {
                if data == "[DONE]" {
                    Value::Null
                } else {
                    Value::String(data.to_string())
                }
            }
        };
        return error_frame(stream_error_message(&payload));
    }
    if data.is_empty() {
        return frame_json(vec![]);
    }
    if data == "[DONE]" {
        return frame_json(vec![("done", Value::Bool(true))]);
    }
    let parsed: Value = match serde_json::from_str(data) {
        Ok(value) => value,
        Err(_) => return error_frame("Gateway sent a malformed SSE frame.".to_string()),
    };
    let parsed = match parsed {
        Value::Object(map) => map,
        _ => return error_frame("Gateway sent a malformed SSE frame.".to_string()),
    };
    if parsed.get("error").is_some_and(|v| !v.is_null())
        || parsed.get("type").is_some_and(|v| v == "error")
    {
        return error_frame(stream_error_message(&Value::Object(parsed)));
    }
    // Current Hermes annotates failed/partial completions as well as emitting
    // non-stop finish reasons. Neither can be overridden by a later [DONE].
    if let Some(Value::Object(hermes)) = parsed.get("hermes") {
        let failed = hermes.get("completed") == Some(&Value::Bool(false))
            || hermes.get("partial") == Some(&Value::Bool(true))
            || hermes.get("failed") == Some(&Value::Bool(true))
            || hermes.get("error").is_some_and(|v| !v.is_null() && v != "");
        if failed {
            return error_frame(stream_error_message(&Value::Object(hermes.clone())));
        }
    }
    match event_type.as_str() {
        "hermes.tool.progress" => {
            return frame_json(vec![("toolProgress", Value::Object(parsed))]);
        }
        "hermes.status" => {
            return frame_json(vec![("status", Value::Object(parsed))]);
        }
        "approval.request" => {
            return frame_json(vec![("approval", Value::Object(parsed))]);
        }
        _ => {}
    }
    let choices = parsed.get("choices");
    // Usage-only chunks and extension events do not carry completion evidence.
    match choices {
        None | Some(Value::Null) => return frame_json(vec![]),
        Some(Value::Array(list)) if list.is_empty() => return frame_json(vec![]),
        _ => {}
    }
    let first = match choices {
        Some(Value::Array(list)) => match &list[0] {
            Value::Object(map) => map,
            _ => return error_frame("Gateway sent malformed SSE choices.".to_string()),
        },
        _ => return error_frame("Gateway sent malformed SSE choices.".to_string()),
    };
    let finish_reason = first.get("finish_reason");
    if let Some(reason) = finish_reason {
        if !reason.is_null() && reason != "stop" {
            return error_frame(format!(
                "Assistant response did not finish successfully (finish_reason: {}).",
                dart_display(reason)
            ));
        }
    }
    let delta = first.get("delta");
    if let Some(delta) = delta {
        if !delta.is_null() && !delta.is_object() {
            return error_frame("Gateway sent a malformed SSE delta.".to_string());
        }
    }
    let delta_map = match delta {
        Some(Value::Object(map)) => Some(map),
        _ => None,
    };
    let content = delta_map.and_then(|map| map.get("content"));
    if let Some(content) = content {
        if !content.is_null() && !content.is_string() {
            return error_frame("Gateway sent malformed SSE content.".to_string());
        }
    }
    let reasoning = delta_map.and_then(|map| map.get("reasoning_content"));
    if let Some(reasoning) = reasoning {
        if !reasoning.is_null() && !reasoning.is_string() {
            return error_frame("Gateway sent malformed SSE reasoning.".to_string());
        }
    }
    let has_tool_calls = delta_map.is_some_and(|map| {
        map.get("tool_calls").is_some_and(|v| !v.is_null())
            || map.get("function_call").is_some_and(|v| !v.is_null())
    });
    frame_json(vec![
        ("token", content.cloned().unwrap_or(Value::Null)),
        ("reasoning", reasoning.cloned().unwrap_or(Value::Null)),
        (
            "successfulFinish",
            Value::Bool(finish_reason == Some(&Value::String("stop".to_string()))),
        ),
        ("hasToolCalls", Value::Bool(has_tool_calls)),
    ])
}

/// Dart string interpolation of a decoded JSON value, for the
/// finish-reason error message.
fn dart_display(value: &Value) -> String {
    match value {
        Value::Null => "null".to_string(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => {
            // Dart jsonDecode yields int for integral literals, double
            // otherwise; double.toString() always shows a decimal point.
            if n.is_i64() || n.is_u64() {
                n.to_string()
            } else if let Some(f) = n.as_f64() {
                if f == f.trunc() && f.abs() < 1e21 {
                    format!("{f:.1}")
                } else {
                    format!("{f}")
                }
            } else {
                n.to_string()
            }
        }
        Value::String(s) => s.clone(),
        Value::Array(list) => {
            let parts: Vec<String> = list.iter().map(dart_display).collect();
            format!("[{}]", parts.join(", "))
        }
        Value::Object(map) => {
            let parts: Vec<String> = map
                .iter()
                .map(|(k, v)| format!("{k}: {}", dart_display(v)))
                .collect();
            format!("{{{}}}", parts.join(", "))
        }
    }
}

fn stream_error_message(payload: &Value) -> String {
    stream_error_message_with_fallback(payload, "Assistant response did not finish successfully.")
}

fn stream_error_message_with_fallback(payload: &Value, fallback: &str) -> String {
    match payload {
        Value::String(text) if !text.trim().is_empty() => text.clone(),
        Value::Object(map) => {
            if let Some(error) = map.get("error") {
                if !error.is_null() {
                    return stream_error_message_with_fallback(error, fallback);
                }
            }
            if let Some(Value::String(message)) = map.get("message") {
                if !message.trim().is_empty() {
                    return message.clone();
                }
            }
            fallback.to_string()
        }
        _ => fallback.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode(frame: &str) -> Value {
        serde_json::from_str::<Value>(&decode_sse_frames(vec![frame.to_string()]))
            .unwrap()
            .as_array()
            .unwrap()[0]
            .clone()
    }

    #[test]
    fn token_frame() {
        let frame =
            decode("data: {\"choices\":[{\"delta\":{\"content\":\"hi\"},\"finish_reason\":null}]}");
        assert_eq!(frame["token"], "hi");
        assert_eq!(frame["successfulFinish"], false);
        assert_eq!(frame["hasToolCalls"], false);
    }

    #[test]
    fn done_and_empty() {
        assert_eq!(decode("data: [DONE]")["done"], true);
        assert_eq!(decode("event: ping"), Value::Object(Map::new()));
        assert_eq!(decode("data: {\"usage\":{}}"), Value::Object(Map::new()));
    }

    #[test]
    fn error_event_is_authoritative() {
        assert_eq!(
            decode("event: error\ndata: [DONE]")["error"],
            "Assistant response did not finish successfully."
        );
        assert_eq!(decode("event: error\ndata: boom")["error"], "boom");
        assert_eq!(
            decode("data: {\"error\":{\"message\":\"nope\"}}")["error"],
            "nope"
        );
    }

    #[test]
    fn hermes_partial_and_finish_reason() {
        assert_eq!(
            decode("data: {\"hermes\":{\"partial\":true},\"choices\":[]}")["error"],
            "Assistant response did not finish successfully."
        );
        assert_eq!(
            decode("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}")["error"],
            "Assistant response did not finish successfully (finish_reason: length)."
        );
    }

    #[test]
    fn malformed_shapes() {
        assert_eq!(
            decode("data: not json")["error"],
            "Gateway sent a malformed SSE frame."
        );
        assert_eq!(
            decode("data: [1]")["error"],
            "Gateway sent a malformed SSE frame."
        );
        assert_eq!(
            decode("data: {\"choices\":{}}")["error"],
            "Gateway sent malformed SSE choices."
        );
        assert_eq!(
            decode("data: {\"choices\":[{\"delta\":{\"content\":3}}]}")["error"],
            "Gateway sent malformed SSE content."
        );
    }

    #[test]
    fn extension_events_and_tool_calls() {
        let frame = decode("event: hermes.tool.progress\ndata: {\"tool\":\"x\"}");
        assert_eq!(frame["toolProgress"]["tool"], "x");
        let frame = decode(
            "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{}],\"reasoning_content\":\"r\"},\"finish_reason\":\"stop\"}]}",
        );
        assert_eq!(frame["hasToolCalls"], true);
        assert_eq!(frame["successfulFinish"], true);
        assert_eq!(frame["reasoning"], "r");
    }

    #[test]
    fn batch_preserves_order() {
        let out = decode_sse_frames(vec![
            "data: {\"choices\":[{\"delta\":{\"content\":\"a\"}}]}".to_string(),
            "data: [DONE]".to_string(),
        ]);
        let parsed: Value = serde_json::from_str(&out).unwrap();
        assert_eq!(parsed[0]["token"], "a");
        assert_eq!(parsed[1]["done"], true);
    }
}
