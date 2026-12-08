//! Pure helpers from `ws_client.dart`.
use serde_json::{Map, Value};

fn canonical(value: &Value) -> Option<Value> {
    match value {
        Value::Object(map) => {
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort_by(|a, b| {
                a.encode_utf16()
                    .collect::<Vec<u16>>()
                    .cmp(&b.encode_utf16().collect::<Vec<u16>>())
            });
            let mut out = Map::new();
            for key in keys {
                out.insert(key.clone(), canonical(&map[key])?);
            }
            Some(Value::Object(out))
        }
        Value::Array(items) => Some(Value::Array(
            items.iter().map(canonical).collect::<Option<Vec<_>>>()?,
        )),
        Value::Number(n) => {
            // Dart jsonEncode double formatting only claimed for integers and
            // integer-valued doubles below 1e15; else Dart fallback.
            let safe = n.is_i64()
                || n.is_u64()
                || n.as_f64()
                    .is_some_and(|f| f.is_finite() && f.fract() == 0.0 && f.abs() < 1e15);
            if safe {
                Some(value.clone())
            } else {
                None
            }
        }
        _ => Some(value.clone()),
    }
}

/// Dart `_canonicalJson`: recursively key-sorted JSON encoding.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_canonical_json(value_json: String) -> Option<String> {
    let value: Value = serde_json::from_str(&value_json).ok()?;
    serde_json::to_string(&canonical(&value)?).ok()
}

/// Dart `isRejectedSubmissionIdError` on code + message.
#[flutter_rust_bridge::frb(sync)]
pub fn ws_rejected_submission_id(code: Option<i32>, message: String) -> bool {
    if code == Some(4094) {
        return true;
    }
    if !matches!(code, Some(4000) | Some(-32602)) {
        return false;
    }
    let lower = message.to_lowercase();
    lower.contains("submission_id")
        && ["extra", "not permitted", "unexpected", "unknown"]
            .iter()
            .any(|needle| lower.contains(needle))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ws_helpers_match_dart() {
        assert_eq!(
            ws_canonical_json(r#"{"b":{"d":1,"c":2},"a":[3]}"#.into()).as_deref(),
            Some(r#"{"a":[3],"b":{"c":2,"d":1}}"#)
        );
        assert_eq!(ws_canonical_json(r#"{"x":0.1}"#.into()), None);
        assert!(ws_rejected_submission_id(Some(4094), "x".into()));
        assert!(ws_rejected_submission_id(
            Some(4000),
            "Extra inputs are not permitted: submission_id".into()
        ));
        assert!(!ws_rejected_submission_id(Some(4001), "submission_id extra".into()));
    }
}
