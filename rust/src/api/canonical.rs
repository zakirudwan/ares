//! Pure pieces of `lib/core/services/canonical_wire.dart`, ported unchanged:
//! the model-confirmation and retained-mutation keys, the retryable-fence
//! predicate, and the result/receipt *shape* transform.
//!
//! Everything stateful stays Dart: revisions, prompts, retained mutations,
//! confirmation tokens, and the `_receipt` side effects (forget / settle /
//! retire superseded / store token). Dart keeps the originals as fallback
//! when the native library is unavailable, and the wire contract is
//! untouched: same keys, same shapes, same field order.

use serde_json::{Map, Value};

/// Dart `jsonEncode` number formatting is only reproduced here for integers
/// and integer-valued doubles below 1e15 (`1.0` -> `1.0` in both). Anything
/// else returns `None` so Dart computes the key itself.
fn dart_number_safe(value: &Value) -> bool {
    match value {
        Value::Number(n) => {
            if n.is_i64() || n.is_u64() {
                true
            } else if let Some(f) = n.as_f64() {
                f.is_finite() && f.fract() == 0.0 && f.abs() < 1e15
            } else {
                false
            }
        }
        Value::Array(items) => items.iter().all(dart_number_safe),
        Value::Object(map) => map.values().all(dart_number_safe),
        _ => true,
    }
}

/// Dart `_sorted`: top-level keys sorted by UTF-16 code unit (Dart
/// `String.compareTo`), nested maps keep their order.
fn sorted_top_level(payload: &Map<String, Value>) -> Map<String, Value> {
    let mut keys: Vec<&String> = payload.keys().collect();
    keys.sort_by(|a, b| {
        a.encode_utf16()
            .collect::<Vec<u16>>()
            .cmp(&b.encode_utf16().collect::<Vec<u16>>())
    });
    let mut out = Map::new();
    for key in keys {
        out.insert(key.clone(), payload[key].clone());
    }
    out
}

fn parse_payload(payload_json: &str) -> Option<Map<String, Value>> {
    let value: Value = serde_json::from_str(payload_json).ok()?;
    let map = value.as_object()?.clone();
    if !dart_number_safe(&Value::Object(map.clone())) {
        return None;
    }
    Some(map)
}

/// Dart `_confirmationKey`: `jsonEncode([owner, _sorted(payload - confirm)])`.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_confirmation_key(owner: String, payload_json: String) -> Option<String> {
    let mut payload = parse_payload(&payload_json)?;
    payload.shift_remove("confirm");
    let key = Value::Array(vec![
        Value::String(owner),
        Value::Object(sorted_top_level(&payload)),
    ]);
    serde_json::to_string(&key).ok()
}

/// Dart `_mutation` retained key:
/// `jsonEncode([owner, operation, _sorted(payload)])`.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_mutation_key(
    owner: String,
    operation: String,
    payload_json: String,
) -> Option<String> {
    let payload = parse_payload(&payload_json)?;
    let key = Value::Array(vec![
        Value::String(owner),
        Value::String(operation),
        Value::Object(sorted_top_level(&payload)),
    ]);
    serde_json::to_string(&key).ok()
}

/// Dart `retryableFence` with a flat error map: only a value pick
/// (`model`/`reasoning`) refused on a named fence may be sent once more.
/// `error_json` is Dart's `jsonEncode(error)`; a non-map error, non-map
/// `data`, non-integer `revision`, or any other reason is not retryable.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_retryable_fence(operation: Option<String>, error_json: String) -> bool {
    if !matches!(operation.as_deref(), Some("model") | Some("reasoning")) {
        return false;
    }
    let Ok(error) = serde_json::from_str::<Value>(&error_json) else {
        return false;
    };
    let Some(data) = error.get("data").and_then(Value::as_object) else {
        return false;
    };
    // Dart `data['revision'] is int`: JSON `1.0` decodes to a double there,
    // and an integer past i64 decodes to a double too.
    let revision_is_int = data
        .get("revision")
        .and_then(Value::as_number)
        .is_some_and(|n| n.is_i64());
    revision_is_int
        && matches!(
            data.get("reason").and_then(Value::as_str),
            Some("revision_conflict") | Some("stale_generation")
        )
}

/// The pure shape half of Dart `adaptResult`/`_receipt`: given the request's
/// source method, wire method, operation, the owner's result map, and the
/// wire `session_id` (JSON-encoded), returns the legacy-shaped result JSON,
/// or `None` when no shape applies (reads, session resume/create snapshot
/// prompts) or the input does not parse. Revision bookkeeping and receipt
/// side effects stay Dart and run before this is consulted.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_adapt_shape(
    source_method: String,
    method: String,
    operation: Option<String>,
    value_json: String,
    wire_session_id_json: String,
) -> Option<String> {
    let value: Value = serde_json::from_str(&value_json).ok()?;
    let mut result = value.as_object()?.clone();
    match operation.as_deref() {
        Some(op) => {
            if op == "model"
                && result.get("status").and_then(Value::as_str) == Some("confirmation_required")
                && result.get("confirm").is_some_and(Value::is_string)
            {
                result.insert("confirm_required".into(), Value::Bool(true));
            } else if op == "branch" {
                let branched = result
                    .get("branched_session_id")
                    .cloned()
                    .unwrap_or(Value::Null);
                let parent: Value =
                    serde_json::from_str(&wire_session_id_json).unwrap_or(Value::Null);
                let copied = result
                    .get("copied_messages")
                    .cloned()
                    .unwrap_or(Value::Null);
                result.insert("session_id".into(), branched.clone());
                result.insert("stored_session_id".into(), branched);
                result.insert("parent_session_id".into(), parent);
                result.insert("message_count".into(), copied);
            } else if op == "model"
                && result.get("status").and_then(Value::as_str) == Some("deferred")
            {
                result.insert("ok".into(), Value::Bool(true));
                result.insert("deferred".into(), Value::Bool(true));
            } else if op == "reasoning" {
                let effort = result.get("effort").cloned().unwrap_or(Value::Null);
                result.insert("ok".into(), Value::Bool(true));
                result.insert("value".into(), effort);
            } else {
                result.insert("ok".into(), Value::Bool(true));
            }
            serde_json::to_string(&Value::Object(result)).ok()
        }
        None => {
            if source_method == "clarify.lock" && method == "clarify.respond" {
                result.insert("status".into(), Value::String("ok".into()));
                result.insert("remaining".into(), Value::Array(vec![]));
                serde_json::to_string(&Value::Object(result)).ok()
            } else {
                None
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn confirmation_key_sorts_top_level_and_drops_confirm() {
        // Dart: jsonEncode(['owner', {'a': 1, 'b': {'z': 1, 'y': 2}}])
        let key = canonical_confirmation_key(
            "owner".into(),
            r#"{"b":{"z":1,"y":2},"confirm":"tok","a":1}"#.into(),
        );
        assert_eq!(
            key.as_deref(),
            Some(r#"["owner",{"a":1,"b":{"z":1,"y":2}}]"#)
        );
    }

    #[test]
    fn confirmation_key_keeps_integer_double_form() {
        let key = canonical_confirmation_key("o".into(), r#"{"temperature":1.0}"#.into());
        assert_eq!(key.as_deref(), Some(r#"["o",{"temperature":1.0}]"#));
    }

    #[test]
    fn confirmation_key_refuses_non_integer_double() {
        // Dart would print 0.1; formatting parity is not claimed, Dart falls back.
        assert_eq!(
            canonical_confirmation_key("o".into(), r#"{"temperature":0.1}"#.into()),
            None
        );
        assert_eq!(
            canonical_confirmation_key("o".into(), "not json".into()),
            None
        );
        assert_eq!(canonical_confirmation_key("o".into(), "[1]".into()), None);
    }

    #[test]
    fn mutation_key_includes_operation() {
        let key = canonical_mutation_key(
            "owner".into(),
            "rename".into(),
            r#"{"title":"x","confirm":"kept"}"#.into(),
        );
        assert_eq!(
            key.as_deref(),
            Some(r#"["owner","rename",{"confirm":"kept","title":"x"}]"#)
        );
    }

    #[test]
    fn retryable_fence_matches_dart() {
        let err = r#"{"code":4001,"data":{"reason":"revision_conflict","revision":7}}"#;
        assert!(canonical_retryable_fence(Some("model".into()), err.into()));
        assert!(canonical_retryable_fence(
            Some("reasoning".into()),
            r#"{"data":{"reason":"stale_generation","revision":0}}"#.into()
        ));
        // Other operations never retry.
        assert!(!canonical_retryable_fence(
            Some("branch".into()),
            err.into()
        ));
        assert!(!canonical_retryable_fence(None, err.into()));
        // Double revision is not a Dart int.
        assert!(!canonical_retryable_fence(
            Some("model".into()),
            r#"{"data":{"reason":"revision_conflict","revision":7.0}}"#.into()
        ));
        // Other reasons / shapes are not retryable.
        assert!(!canonical_retryable_fence(
            Some("model".into()),
            r#"{"data":{"reason":"invalid_params","revision":7}}"#.into()
        ));
        assert!(!canonical_retryable_fence(
            Some("model".into()),
            "[]".into()
        ));
        assert!(!canonical_retryable_fence(
            Some("model".into()),
            r#"{"data":"x"}"#.into()
        ));
    }

    #[test]
    fn adapt_shape_receipts() {
        let shape = |op: &str, value: &str| {
            canonical_adapt_shape(
                "config.set".into(),
                "session.mutate".into(),
                Some(op.into()),
                value.into(),
                r#""s1""#.into(),
            )
        };
        assert_eq!(
            shape("rename", r#"{"revision":3}"#).as_deref(),
            Some(r#"{"revision":3,"ok":true}"#)
        );
        assert_eq!(
            shape(
                "model",
                r#"{"status":"confirmation_required","confirm":"tok"}"#
            )
            .as_deref(),
            Some(r#"{"status":"confirmation_required","confirm":"tok","confirm_required":true}"#)
        );
        // Confirmation without a string token is a plain ok receipt in Dart.
        assert_eq!(
            shape("model", r#"{"status":"confirmation_required"}"#).as_deref(),
            Some(r#"{"status":"confirmation_required","ok":true}"#)
        );
        assert_eq!(
            shape("model", r#"{"status":"deferred"}"#).as_deref(),
            Some(r#"{"status":"deferred","ok":true,"deferred":true}"#)
        );
        assert_eq!(
            shape("reasoning", r#"{"effort":"high"}"#).as_deref(),
            Some(r#"{"effort":"high","ok":true,"value":"high"}"#)
        );
        assert_eq!(
            shape(
                "branch",
                r#"{"branched_session_id":"s2","copied_messages":4}"#
            )
            .as_deref(),
            Some(
                r#"{"branched_session_id":"s2","copied_messages":4,"session_id":"s2","stored_session_id":"s2","parent_session_id":"s1","message_count":4}"#
            )
        );
    }

    #[test]
    fn adapt_shape_clarify_and_none() {
        assert_eq!(
            canonical_adapt_shape(
                "clarify.lock".into(),
                "clarify.respond".into(),
                None,
                r#"{"status":"answered"}"#.into(),
                "null".into(),
            )
            .as_deref(),
            Some(r#"{"status":"ok","remaining":[]}"#)
        );
        // Reads and snapshot methods have no pure shape; Dart handles them.
        assert_eq!(
            canonical_adapt_shape(
                "session.resume".into(),
                "session.resume".into(),
                None,
                r#"{"session_id":"s1"}"#.into(),
                "null".into(),
            ),
            None
        );
    }
}
