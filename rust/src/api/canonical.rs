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


/// Dart `canonicalConfigAvailable`: owner-served `config.set` keys, with
/// `scope` only on reasoning/yolo. Sets copied verbatim from Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_config_available(key: String, scope: Option<String>) -> bool {
    const KEYS: &[&str] = &[
        "busy", "verbose", "yolo", "model", "reasoning", "fast", "daybreak",
        "personality", "approvals.mode", "voice.voice_chat_mode",
        "display.message_reactions", "display.in_app_tips",
        "display.in_app_tours",
    ];
    KEYS.contains(&key.as_str())
        && (scope.is_none() || matches!(key.as_str(), "reasoning" | "yolo"))
}

/// Dart `canonicalModelPick`: model name plus optional `--provider id` and
/// trailing `--session`. Returns the payload JSON, or `None` for no canonical
/// form (Dart fallback then answers the same null). Non-ASCII input returns
/// `None`: Dart trim/`\s` whitespace semantics stay Dart's there.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_model_pick(value: Option<String>) -> Option<String> {
    let value = value.unwrap_or_default();
    if !value.is_ascii() {
        return None;
    }
    let tokens: Vec<&str> = value
        .trim_matches(|c: char| c.is_ascii_whitespace())
        .split(|c: char| c.is_ascii_whitespace())
        .filter(|t| !t.is_empty())
        .collect();
    let model = *tokens.first()?;
    if model.starts_with('-') {
        return None;
    }
    let mut flags = &tokens[1..];
    if flags.last() == Some(&"--session") {
        flags = &flags[..flags.len() - 1];
    }
    let mut out = Map::new();
    out.insert("model".into(), Value::String(model.into()));
    if flags.is_empty() {
        return serde_json::to_string(&Value::Object(out)).ok();
    }
    if flags.len() != 2 || flags[0] != "--provider" || flags[1].starts_with('-') {
        return None;
    }
    out.insert("provider".into(), Value::String(flags[1].into()));
    serde_json::to_string(&Value::Object(out)).ok()
}

/// Dart `CanonicalWire.promptRequestParams`: legacy-shaped server-request
/// params for a canonical approval/clarify prompt. Values pass through as
/// JSON; field order matches Dart's map literals. `None` = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_prompt_request_params(
    kind: String,
    session_id: String,
    prompt_json: String,
) -> Option<String> {
    let prompt: Value = serde_json::from_str(&prompt_json).ok()?;
    let prompt = prompt.as_object()?;
    let choices = match prompt.get("choices") {
        Some(Value::Array(items)) => Value::Array(items.clone()),
        _ => Value::Array(vec![]),
    };
    let mut out = Map::new();
    out.insert("session_id".into(), Value::String(session_id));
    if kind == "clarify" {
        if let Some(answers) = prompt.get("answers").filter(|v| !v.is_null()) {
            out.insert("answers".into(), answers.clone());
        }
        let questions = match prompt.get("questions") {
            Some(Value::Array(_)) => prompt["questions"].clone(),
            _ => {
                let mut q = Map::new();
                q.insert(
                    "qid".into(),
                    prompt.get("prompt_id").cloned().unwrap_or(Value::Null),
                );
                q.insert(
                    "question".into(),
                    prompt.get("question").cloned().unwrap_or(Value::Null),
                );
                q.insert("choices".into(), choices);
                q.insert(
                    "multi_select".into(),
                    Value::Bool(prompt.get("multi_select") == Some(&Value::Bool(true))),
                );
                Value::Array(vec![Value::Object(q)])
            }
        };
        out.insert("questions".into(), questions);
    } else {
        let allow_permanent = choices
            .as_array()
            .is_some_and(|items| items.iter().any(|c| c.as_str() == Some("always")));
        out.insert(
            "request_id".into(),
            prompt.get("prompt_id").cloned().unwrap_or(Value::Null),
        );
        out.insert(
            "command".into(),
            prompt.get("command").cloned().unwrap_or(Value::Null),
        );
        out.insert(
            "description".into(),
            prompt.get("description").cloned().unwrap_or(Value::Null),
        );
        out.insert("choices".into(), choices);
        out.insert("allow_permanent".into(), Value::Bool(allow_permanent));
        if let Some(edit) = prompt.get("edit").filter(|v| !v.is_null()) {
            out.insert("edit".into(), edit.clone());
        }
    }
    serde_json::to_string(&Value::Object(out)).ok()
}


/// Dart `CanonicalWire._owner`: jsonEncode([profile-or-default, sessionId]).
/// Inputs are Dart jsonEncode of each value.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_owner_key(session_id_json: String, profile_json: String) -> Option<String> {
    let session: Value = serde_json::from_str(&session_id_json).ok()?;
    let profile: Value = serde_json::from_str(&profile_json).ok()?;
    let profile = match profile.as_str() {
        Some(p) if !p.is_empty() => Value::String(p.into()),
        _ => Value::String("default".into()),
    };
    serde_json::to_string(&Value::Array(vec![profile, session])).ok()
}

/// Dart `CanonicalWireRefusal.fromData` parse: returns
/// {"kind","method","subject"} JSON or None when not a refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_refusal_from_data(data_json: String) -> Option<String> {
    let data: Value = serde_json::from_str(&data_json).ok()?;
    let data = data.as_object()?;
    if data.get("reason").and_then(Value::as_str) != Some("canonical_unavailable") {
        return None;
    }
    let kind = data.get("kind").and_then(Value::as_str)?;
    if !matches!(
        kind,
        "setting" | "method" | "sessionOptions" | "promptStale"
            | "revisionUnavailable" | "generationUnavailable" | "messageNotSaved"
    ) {
        return None;
    }
    // Non-string method/subject: Dart toString() formatting stays Dart's.
    let text = |v: Option<&Value>| match v {
        None | Some(Value::Null) => Some(String::new()),
        Some(Value::String(s)) => Some(s.clone()),
        Some(_) => None,
    };
    let mut out = Map::new();
    out.insert("kind".into(), Value::String(kind.into()));
    out.insert("method".into(), Value::String(text(data.get("method"))?));
    out.insert("subject".into(), Value::String(text(data.get("subject"))?));
    serde_json::to_string(&Value::Object(out)).ok()
}

/// Dart `CanonicalWire._create` transform. Returns {"ok": params} or
/// {"unsupported": [keys]} (Dart then throws the refusal itself).
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_create_params(input_json: String) -> Option<String> {
    const CREATE_KEYS: &[&str] = &[
        "request_id", "source", "cwd", "model", "provider", "toolsets",
        "reasoning", "profile", "title", "hidden", "follow_profile_config",
        "service_tier", "cwd_explicit",
    ];
    const SOURCES: &[&str] = &["cli", "tui", "gui", "acp", "tool", "oneshot"];
    let input: Value = serde_json::from_str(&input_json).ok()?;
    let mut params = input.as_object()?.clone();
    let effort = params.shift_remove("reasoning_effort");
    let fast = params.shift_remove("fast");
    let picked = params.get("service_tier").cloned();
    let room_plumbing = params.shift_remove("room_plumbing");
    if room_plumbing == Some(Value::Bool(true)) {
        params.insert("follow_profile_config".into(), Value::Bool(true));
    }
    if let Some(Value::String(e)) = &effort {
        if !e.is_empty() {
            params.insert("reasoning".into(), Value::String(e.clone()));
        }
    }
    if !matches!(&picked, Some(Value::String(s)) if !s.is_empty()) {
        params.shift_remove("service_tier");
        if fast == Some(Value::Bool(true)) {
            params.insert("service_tier".into(), Value::String("priority".into()));
        }
        if fast == Some(Value::Bool(false)) {
            params.insert("service_tier".into(), Value::String("normal".into()));
        }
    }
    if !matches!(params.get("cwd_explicit"), Some(Value::Bool(_))) {
        params.shift_remove("cwd_explicit");
    }
    let unsupported: Vec<Value> = params
        .keys()
        .filter(|k| !CREATE_KEYS.contains(&k.as_str()))
        .map(|k| Value::String(k.clone()))
        .collect();
    let mut out = Map::new();
    if unsupported.is_empty() {
        if !matches!(params.get("source").and_then(Value::as_str), Some(s) if SOURCES.contains(&s)) {
            params.insert("source".into(), Value::String("gui".into()));
        }
        out.insert("ok".into(), Value::Object(params));
    } else {
        out.insert("unsupported".into(), Value::Array(unsupported));
    }
    serde_json::to_string(&Value::Object(out)).ok()
}


/// Dart `_retireSuperseded` plan (CanonicalWireCore shadow slice): keys of
/// retained value-setting mutations of `owner` whose expected_revision is
/// below `revision`. Input is a JSON object key -> mutation. None = fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_retire_superseded_keys(
    mutations_json: String,
    owner: String,
    revision: i32,
) -> Option<String> {
    let value: Value = serde_json::from_str(&mutations_json).ok()?;
    let map = value.as_object()?;
    const VALUES: [&str; 5] = ["rename", "archive", "model", "reasoning", "workspace"];
    let mut out: Vec<Value> = Vec::new();
    for (key, mutation) in map {
        let parts: Value = serde_json::from_str(key).ok()?;
        let parts = parts.as_array()?;
        if parts.len() < 2 {
            return None;
        }
        let expected = mutation.get("expected_revision")?.as_i64()?;
        if parts[0].as_str() == Some(owner.as_str())
            && parts[1].as_str().is_some_and(|op| VALUES.contains(&op))
            && expected < i64::from(revision)
        {
            out.push(Value::String(key.clone()));
        }
    }
    Some(Value::Array(out).to_string())
}

/// Dart `noteEvent` plan (CanonicalWireCore shadow slice): which revision
/// to store, whether to retire superseded mutations, and any model
/// confirmation to retain. Dart applies the plan to its maps; None means
/// Dart runs the original. Output JSON keys: revision, retire,
/// confirmation_payload, confirmation_token.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_note_event_plan(
    event_type: String,
    session_id: Option<String>,
    payload_json: String,
    current_revision: Option<i32>,
) -> Option<String> {
    let payload: Value = serde_json::from_str(&payload_json).ok()?;
    let payload = payload.as_object()?;
    let mut out = Map::new();
    out.insert("revision".into(), Value::Null);
    out.insert("retire".into(), Value::Bool(false));
    out.insert("confirmation_payload".into(), Value::Null);
    out.insert("confirmation_token".into(), Value::Null);
    let (Some(session_id), Some(revision)) = (session_id, payload.get("revision").and_then(Value::as_i64)) else {
        return Some(Value::Object(out).to_string());
    };
    if event_type == "session.info" {
        out.insert("revision".into(), Value::from(revision));
    } else if event_type == "session.updated" {
        let announced = payload.get("session_id").filter(|v| !v.is_null());
        let same = announced.is_none_or(|v| v.as_str() == Some(session_id.as_str()));
        if same && revision > i64::from(current_revision.unwrap_or(-1)) {
            out.insert("revision".into(), Value::from(revision));
            out.insert("retire".into(), Value::Bool(true));
        }
        if payload.get("operation").and_then(Value::as_str) == Some("model")
            && payload.get("status").and_then(Value::as_str) == Some("confirmation_required")
            && payload.get("confirm").and_then(Value::as_str).is_some()
            && payload.get("payload").is_some_and(Value::is_object)
        {
            out.insert("confirmation_payload".into(), payload["payload"].clone());
            out.insert("confirmation_token".into(), payload["confirm"].clone());
        }
    }
    Some(Value::Object(out).to_string())
}

/// Dart `_adoptSnapshotPrompts` validity plan: the prompts to record, as a
/// JSON list of id/kind/generation/prompt. Dart stores them and builds rows.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_snapshot_prompts_plan(value_json: String) -> Option<String> {
    let value: Value = serde_json::from_str(&value_json).ok()?;
    let value = value.as_object()?;
    let mut out: Vec<Value> = Vec::new();
    if value.get("session_id").and_then(Value::as_str).is_none() {
        return Some("[]".into());
    }
    let Some(prompts) = value.get("prompts").and_then(Value::as_array) else {
        return Some("[]".into());
    };
    for raw in prompts {
        let Some(prompt) = raw.as_object() else { continue };
        let kind = prompt.get("kind").and_then(Value::as_str);
        let id = prompt.get("prompt_id").and_then(Value::as_str);
        let generation = prompt
            .get("execution_generation")
            .filter(|v| !v.is_null())
            .or_else(|| value.get("execution_generation"))
            .and_then(Value::as_i64);
        if let (Some(kind @ ("approval" | "clarify")), Some(id), Some(generation)) =
            (kind, id, generation)
        {
            let mut row = Map::new();
            row.insert("id".into(), Value::String(id.into()));
            row.insert("kind".into(), Value::String(kind.into()));
            row.insert("generation".into(), Value::from(generation));
            row.insert("prompt".into(), raw.clone());
            out.push(Value::Object(row));
        }
    }
    Some(Value::Array(out).to_string())
}

/// Dart `adoptPromptEvent` validity plan: JSON id/kind/generation, or the
/// string null when the event is not a canonical prompt.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_prompt_event_plan(
    event_type: String,
    session_id: Option<String>,
    payload_json: String,
    envelope_generation_json: String,
) -> Option<String> {
    let kind = match event_type.as_str() {
        "approval.request" => "approval",
        "clarify.request" => "clarify",
        _ => return Some("null".into()),
    };
    let payload: Value = serde_json::from_str(&payload_json).ok()?;
    let envelope: Value = serde_json::from_str(&envelope_generation_json).ok()?;
    let generation = if envelope.is_null() {
        payload.get("execution_generation").and_then(Value::as_i64)
    } else {
        envelope.as_i64()
    };
    let id = payload.get("prompt_id").and_then(Value::as_str);
    match (session_id, id, generation) {
        (Some(_), Some(id), Some(generation)) => {
            let mut row = Map::new();
            row.insert("id".into(), Value::String(id.into()));
            row.insert("kind".into(), Value::String(kind.into()));
            row.insert("generation".into(), Value::from(generation));
            Some(Value::Object(row).to_string())
        }
        _ => Some("null".into()),
    }
}

/// Dart `settlePromptEvent` id plan: the prompt id to remove, empty when
/// the event settles nothing. Dart checks it actually holds the prompt.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_settle_prompt_id(event_type: String, payload_json: String) -> Option<String> {
    if !event_type.ends_with(".settled") {
        return Some(String::new());
    }
    let payload: Value = serde_json::from_str(&payload_json).ok()?;
    Some(
        payload
            .get("prompt_id")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
    )
}


/// Dart `_mutation` state plan (CanonicalWireCore slice): which retained
/// mutations to prune (another control of the same owner), and whether the
/// retained request answers, a fence is missing, or a new mutation is made.
/// Dart applies prune first, exactly like the original, then acts on action:
/// retained, revision, generation, or create. None means Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_mutation_plan(
    mutations_json: String,
    key: String,
    owner: String,
    revision: Option<i32>,
    with_generation: bool,
    generation: Option<i32>,
) -> Option<String> {
    let value: Value = serde_json::from_str(&mutations_json).ok()?;
    let map = value.as_object()?;
    let mut prune: Vec<Value> = Vec::new();
    for other in map.keys() {
        if other == &key {
            continue;
        }
        let parts: Value = serde_json::from_str(other).ok()?;
        let parts = parts.as_array()?;
        if parts.first().and_then(Value::as_str) == Some(owner.as_str()) {
            prune.push(Value::String(other.clone()));
        }
    }
    let action = if map.contains_key(&key) {
        "retained"
    } else if revision.is_none() {
        "revision"
    } else if with_generation && generation.is_none() {
        "generation"
    } else {
        "create"
    };
    let mut out = Map::new();
    out.insert("prune".into(), Value::Array(prune));
    out.insert("action".into(), Value::String(action.into()));
    Some(Value::Object(out).to_string())
}

/// Dart `_promptResponse` selection plan: which held prompt answers, or a
/// stale refusal. prompts_json is a list of id/kind/session_id/generation;
/// generations_json maps session_id to its current generation or null.
/// Output JSON: id (string or null). None means Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_prompt_response_plan(
    prompts_json: String,
    approval: bool,
    named_json: String,
    requested_json: String,
    generations_json: String,
) -> Option<String> {
    let prompts: Value = serde_json::from_str(&prompts_json).ok()?;
    let prompts = prompts.as_array()?;
    let named: Value = serde_json::from_str(&named_json).ok()?;
    let requested: Value = serde_json::from_str(&requested_json).ok()?;
    let generations: Value = serde_json::from_str(&generations_json).ok()?;
    let generations = generations.as_object()?;
    let want_kind = if approval { "approval" } else { "clarify" };
    let mut chosen: Option<&Map<String, Value>> = None;
    if let Some(named) = named.as_str().filter(|n| !n.is_empty()) {
        chosen = prompts
            .iter()
            .filter_map(Value::as_object)
            .find(|row| row.get("id").and_then(Value::as_str) == Some(named));
        if chosen.is_none() {
            // Named but not held: Dart refuses (prompt null).
            return Some(r#"{"id":null}"#.into());
        }
    } else if let Some(requested) = requested.as_str() {
        let open: Vec<&Map<String, Value>> = prompts
            .iter()
            .filter_map(Value::as_object)
            .filter(|row| {
                row.get("session_id").and_then(Value::as_str) == Some(requested)
                    && row.get("kind").and_then(Value::as_str) == Some(want_kind)
            })
            .collect();
        if open.len() == 1 {
            chosen = Some(open[0]);
        }
    }
    let Some(prompt) = chosen else {
        return Some(r#"{"id":null}"#.into());
    };
    let session_id = prompt.get("session_id").and_then(Value::as_str)?;
    let kind_ok = prompt.get("kind").and_then(Value::as_str) == Some(want_kind);
    let requested_ok = requested
        .as_str()
        .is_none_or(|r| r == session_id);
    let generation_ok = prompt.get("generation").and_then(Value::as_i64)
        == generations
            .get(session_id)
            .and_then(Value::as_i64)
            .map(Some)
            .unwrap_or(None)
            .filter(|_| generations.contains_key(session_id));
    if !kind_ok || !requested_ok || !generation_ok {
        return Some(r#"{"id":null}"#.into());
    }
    let id = prompt.get("id").and_then(Value::as_str)?;
    let mut out = Map::new();
    out.insert("id".into(), Value::String(id.into()));
    Some(Value::Object(out).to_string())
}

/// Dart `noteFailure` plan: whether the typed refusal settles the retained
/// edit, and the revision to store (null keeps the current one). A missing
/// operation or a transport error (no string reason) applies nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_failure_plan(
    operation: Option<String>,
    error_json: String,
    current_revision: Option<i32>,
) -> Option<String> {
    let error: Value = serde_json::from_str(&error_json).ok()?;
    let mut out = Map::new();
    out.insert("apply".into(), Value::Bool(false));
    out.insert("revision".into(), Value::Null);
    if operation.is_none() {
        return Some(Value::Object(out).to_string());
    }
    let Some(data) = error.get("data").and_then(Value::as_object) else {
        return Some(Value::Object(out).to_string());
    };
    if data.get("reason").and_then(Value::as_str).is_none() {
        return Some(Value::Object(out).to_string());
    }
    out.insert("apply".into(), Value::Bool(true));
    if let Some(revision) = data.get("revision").and_then(Value::as_i64) {
        if revision > i64::from(current_revision.unwrap_or(-1)) {
            out.insert("revision".into(), Value::from(revision));
        }
    }
    Some(Value::Object(out).to_string())
}

/// Dart `_botDelivery`: closed key set, author keyed by sender connection,
/// sender stamp qualified with that connection. ASCII-only sender fields;
/// anything else returns None so Dart trims and stamps itself.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_bot_delivery(params_json: String) -> Option<String> {
    let params: Value = serde_json::from_str(&params_json).ok()?;
    let params = params.as_object()?;
    if !dart_number_safe(&Value::Object(params.clone())) {
        return None;
    }
    if !params.keys().any(|k| k.starts_with("from_")) {
        return Some(Value::Object(params.clone()).to_string());
    }
    let text = |key: &str| -> Option<String> {
        match params.get(key) {
            None | Some(Value::Null) => Some(String::new()),
            Some(Value::String(s)) if s.is_ascii() => Some(s.trim().to_string()),
            Some(Value::Number(n)) => Some(n.to_string()),
            Some(Value::Bool(b)) => Some(b.to_string()),
            _ => None,
        }
    };
    let profile = text("from_profile")?;
    let connection = text("from_connection")?;
    let handle_raw = text("from_handle")?;
    let handle = handle_raw.strip_prefix('@').unwrap_or(&handle_raw);
    let mut rest = Map::new();
    for (key, value) in params {
        if !matches!(
            key.as_str(),
            "from_profile" | "from_handle" | "from_connection"
        ) {
            rest.insert(key.clone(), value.clone());
        }
    }
    if profile.is_empty() {
        return Some(Value::Object(rest).to_string());
    }
    let relay_ok = |s: &str| {
        !s.is_empty()
            && s.len() <= 64
            && s.chars().next().is_some_and(|c| c.is_ascii_alphanumeric())
            && s.chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    };
    if let Some(message) = rest.get("message").and_then(Value::as_str) {
        if relay_ok(handle) && relay_ok(&connection) {
            if let Some(stamped) = stamp_sender(message, handle, &connection) {
                rest.insert("message".into(), Value::String(stamped));
            }
        }
    }
    let mut author = Map::new();
    author.insert(
        "id".into(),
        Value::String(if connection.is_empty() {
            format!("bot:{profile}")
        } else {
            format!("bot:{connection}/{profile}")
        }),
    );
    author.insert(
        "name".into(),
        Value::String(if handle.is_empty() {
            profile.clone()
        } else {
            handle.to_string()
        }),
    );
    author.insert("is_bot".into(), Value::Bool(true));
    rest.insert("author".into(), Value::Object(author));
    Some(Value::Object(rest).to_string())
}

/// Dart `_relaySenderStamp` replace: a leading sender stamp gains the
/// connection after its handle. None when the stamp does not match.
fn stamp_sender(message: &str, handle: &str, connection: &str) -> Option<String> {
    let prefix = "Message from \u{1f916} ";
    let rest = message.strip_prefix(prefix)?;
    // Non-greedy up to the first " (@HANDLE): " with a relay handle inside.
    let mut search = 0;
    while let Some(at) = rest[search..].find(" (@") {
        let start = search + at;
        let after = &rest[start + 3..];
        if let Some(close) = after.find("): ") {
            let inside = &after[..close];
            if !inside.is_empty()
                && inside
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
            {
                return Some(format!(
                    "{prefix}{} (@{handle}@{connection}): {}",
                    &rest[..start],
                    &after[close + 3..]
                ));
            }
        }
        search = start + 3;
    }
    None
}


/// Dart `prepare` dispatch plan (CanonicalWireCore slice): for the
/// mutation/activate/resume/generation/submission/refusal methods, the
/// action, operation, payload and session override. Config, create,
/// prompt-response, clarify-lock and bot methods keep their Dart paths
/// (their pure pieces already live here) and return action dart.
/// Branch without a durable id but with a count refuses message_not_saved.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_prepare_plan(method: String, params_json: String) -> Option<String> {
    let params: Value = serde_json::from_str(&params_json).ok()?;
    let params = params.as_object()?;
    if !dart_number_safe(&Value::Object(params.clone())) {
        return None;
    }
    let mut out = Map::new();
    let mut payload = Map::new();
    let (action, operation, with_generation): (&str, Option<&str>, bool) = match method.as_str() {
        "session.title" => {
            payload.insert("title".into(), params.get("title").cloned().unwrap_or(Value::Null));
            ("mutate", Some("rename"), false)
        }
        "session.archive" => {
            payload.insert("archived".into(), params.get("archived").cloned().unwrap_or(Value::Null));
            ("mutate", Some("archive"), false)
        }
        "session.compress" => {
            if let Some(focus) = params.get("focus_topic").and_then(Value::as_str).filter(|f| !f.is_empty()) {
                payload.insert("focus".into(), Value::String(focus.into()));
            }
            ("mutate", Some("compress"), true)
        }
        "session.branch" | "session.branch_stored" | "session.branch_whole" => {
            let through = params.get("through_message_id").filter(|v| !v.is_null());
            if through.is_none() && params.get("count").is_some_and(|v| !v.is_null()) {
                out.insert("action".into(), Value::String("refusal_message_not_saved".into()));
                return Some(Value::Object(out).to_string());
            }
            let title = params.get("title").filter(|v| !v.is_null())
                .or_else(|| params.get("name"));
            if let Some(title) = title.and_then(Value::as_str).filter(|t| !t.is_empty()) {
                payload.insert("title".into(), Value::String(title.into()));
            }
            if let Some(through) = through.and_then(Value::as_i64).filter(|t| *t > 0) {
                payload.insert("through_message_id".into(), Value::from(through));
            }
            ("mutate", Some("branch"), true)
        }
        "session.cwd.set" | "session.workspace.move" => {
            payload.insert("cwd".into(), params.get("cwd").cloned().unwrap_or(Value::Null));
            ("mutate", Some("workspace"), true)
        }
        "session.activate" => ("activate", None, false),
        "session.resume" => {
            if !params.contains_key("lazy") && !params.contains_key("inline_images") {
                ("same", None, false)
            } else {
                ("resume_strip", None, false)
            }
        }
        "session.interrupt" | "session.redirect" | "session.steer" => {
            if params.get("execution_generation").and_then(Value::as_i64).is_some() {
                ("same", None, false)
            } else {
                ("generation", None, false)
            }
        }
        "prompt.submit" => {
            let id = params.get("submission_id").filter(|v| !v.is_null())
                .or_else(|| params.get("input_id"));
            if id.and_then(Value::as_str).is_some_and(|i| !i.is_empty()) {
                ("same", None, false)
            } else {
                ("submission_id", None, false)
            }
        }
        "config.set" | "session.create" | "approval.respond" | "clarify.respond"
        | "clarify.lock" | "bot_relay.deliver" => ("dart", None, false),
        _ => {
            let owner_is_session = params.get("owner")
                .and_then(Value::as_object)
                .and_then(|o| o.get("type"))
                .and_then(Value::as_str) == Some("session");
            let unserved = matches!(method.as_str(), "sudo.respond" | "secret.respond")
                || (method.starts_with("connect")
                    && owner_is_session
                    && !matches!(
                        method.as_str(),
                        "connection.respond" | "connectors.operation.status"
                            | "connectors.operation.wake" | "connectors.connect"
                    ));
            if unserved {
                ("refusal_method", None, false)
            } else {
                ("same", None, false)
            }
        }
    };
    out.insert("action".into(), Value::String(action.into()));
    out.insert(
        "operation".into(),
        operation.map_or(Value::Null, |op| Value::String(op.into())),
    );
    out.insert("with_generation".into(), Value::Bool(with_generation));
    out.insert("payload".into(), Value::Object(payload));
    let session = match method.as_str() {
        "session.branch" | "session.branch_stored" | "session.branch_whole" => params
            .get("parent_session_id")
            .filter(|v| !v.is_null())
            .or_else(|| params.get("session_id"))
            .cloned()
            .unwrap_or(Value::Null),
        "session.workspace.move" => params
            .get("session_key")
            .filter(|v| !v.is_null())
            .or_else(|| params.get("session_id"))
            .cloned()
            .unwrap_or(Value::Null),
        _ => Value::Null,
    };
    out.insert("session".into(), session);
    Some(Value::Object(out).to_string())
}

/// Dart `_forget` map-state plan: retained-mutation keys whose request_id
/// equals the wire request_id (JSON equality; missing equals missing, as
/// Dart null == null). None = Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_forget_keys(mutations_json: String, wire_json: String) -> Option<String> {
    let mutations: Value = serde_json::from_str(&mutations_json).ok()?;
    let wire: Value = serde_json::from_str(&wire_json).ok()?;
    let target = wire.get("request_id").cloned().unwrap_or(Value::Null);
    let mut out = Vec::new();
    for (key, mutation) in mutations.as_object()? {
        if mutation.get("request_id").cloned().unwrap_or(Value::Null) == target {
            out.push(Value::String(key.clone()));
        }
    }
    Some(Value::Array(out).to_string())
}

/// Dart `_settleConfirmation` map-state plan: the confirmation key to
/// remove, empty string for no removal, None = Dart fallback.
/// `tokens_json` maps confirmation key to its held token.
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_settle_confirmation_key(wire_json: String, tokens_json: String) -> Option<String> {
    let wire: Value = serde_json::from_str(&wire_json).ok()?;
    let tokens: Value = serde_json::from_str(&tokens_json).ok()?;
    if wire.get("operation").and_then(Value::as_str) != Some("model") {
        return Some(String::new());
    }
    let payload = wire.get("payload")?.as_object()?;
    let confirm = payload.get("confirm")?.as_str()?;
    let owner = canonical_owner_key(
        wire.get("session_id").cloned().unwrap_or(Value::Null).to_string(),
        wire.get("profile").cloned().unwrap_or(Value::Null).to_string(),
    )?;
    let key = canonical_confirmation_key(owner, Value::Object(payload.clone()).to_string())?;
    if tokens.get(&key).and_then(Value::as_str) == Some(confirm) {
        Some(key)
    } else {
        Some(String::new())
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
    #[test]
    fn config_available_matches_dart_sets() {
        assert!(canonical_config_available("model".into(), None));
        assert!(canonical_config_available("reasoning".into(), Some("global".into())));
        assert!(canonical_config_available("yolo".into(), Some("global".into())));
        assert!(!canonical_config_available("model".into(), Some("global".into())));
        assert!(!canonical_config_available("wake_word.capture".into(), None));
        assert!(canonical_config_available("voice.voice_chat_mode".into(), None));
    }

    #[test]
    fn model_pick_matches_dart() {
        assert_eq!(canonical_model_pick(Some("gpt-x".into())).as_deref(), Some(r#"{"model":"gpt-x"}"#));
        assert_eq!(
            canonical_model_pick(Some(" gpt-x --provider openai --session ".into())).as_deref(),
            Some(r#"{"model":"gpt-x","provider":"openai"}"#)
        );
        assert_eq!(canonical_model_pick(Some("gpt-x --session".into())).as_deref(), Some(r#"{"model":"gpt-x"}"#));
        assert_eq!(canonical_model_pick(Some("-x".into())), None);
        assert_eq!(canonical_model_pick(Some("gpt-x --bogus".into())), None);
        assert_eq!(canonical_model_pick(Some("gpt-x --provider -y".into())), None);
        assert_eq!(canonical_model_pick(None), None);
        assert_eq!(canonical_model_pick(Some("gpt-\u{e9}".into())), None);
    }

    #[test]
    fn prompt_params_match_dart() {
        assert_eq!(
            canonical_prompt_request_params("approval".into(), "s1".into(),
                r#"{"prompt_id":"p1","command":"rm","description":"d","choices":["once","always"],"edit":{"x":1}}"#.into()).as_deref(),
            Some(r#"{"session_id":"s1","request_id":"p1","command":"rm","description":"d","choices":["once","always"],"allow_permanent":true,"edit":{"x":1}}"#)
        );
        assert_eq!(
            canonical_prompt_request_params("clarify".into(), "s1".into(),
                r#"{"prompt_id":"p2","question":"q?","choices":["a"],"multi_select":true}"#.into()).as_deref(),
            Some(r#"{"session_id":"s1","questions":[{"qid":"p2","question":"q?","choices":["a"],"multi_select":true}]}"#)
        );
        assert_eq!(
            canonical_prompt_request_params("clarify".into(), "s1".into(),
                r#"{"answers":[1],"questions":[{"qid":"p"}]}"#.into()).as_deref(),
            Some(r#"{"session_id":"s1","answers":[1],"questions":[{"qid":"p"}]}"#)
        );
    }
    #[test]
    fn owner_refusal_create_match_dart() {
        assert_eq!(canonical_owner_key(r#""s1""#.into(), "null".into()).as_deref(), Some(r#"["default","s1"]"#));
        assert_eq!(canonical_owner_key("null".into(), r#""prof""#.into()).as_deref(), Some(r#"["prof",null]"#));
        assert_eq!(
            canonical_refusal_from_data(r#"{"reason":"canonical_unavailable","kind":"setting","method":"config.set","subject":"x"}"#.into()).as_deref(),
            Some(r#"{"kind":"setting","method":"config.set","subject":"x"}"#)
        );
        assert_eq!(canonical_refusal_from_data(r#"{"reason":"other"}"#.into()), None);
        assert_eq!(
            canonical_create_params(r#"{"source":"desktop","reasoning_effort":"high","fast":true,"cwd_explicit":"yes"}"#.into()).as_deref(),
            Some(r#"{"ok":{"source":"gui","reasoning":"high","service_tier":"priority"}}"#)
        );
        assert_eq!(
            canonical_create_params(r#"{"bogus":1,"also":2}"#.into()).as_deref(),
            Some(r#"{"unsupported":["bogus","also"]}"#)
        );
    }

    #[test]
    fn retire_superseded_matches_dart() {
        let mutations = r#"{"[\"o1\",\"model\",{}]":{"expected_revision":2},"[\"o1\",\"branch\",{}]":{"expected_revision":1},"[\"o2\",\"rename\",{}]":{"expected_revision":1},"[\"o1\",\"archive\",{}]":{"expected_revision":5}}"#;
        let keys = canonical_retire_superseded_keys(mutations.into(), "o1".into(), 3).unwrap();
        assert_eq!(keys, r#"["[\"o1\",\"model\",{}]"]"#);
        assert_eq!(canonical_retire_superseded_keys("{}".into(), "o1".into(), 3).as_deref(), Some("[]"));
        assert_eq!(canonical_retire_superseded_keys("[]".into(), "o1".into(), 3), None);
    }
    #[test]
    fn note_event_and_prompt_plans_match_dart() {
        let plan = canonical_note_event_plan(
            "session.updated".into(), Some("s1".into()),
            r#"{"revision":5,"operation":"model","status":"confirmation_required","confirm":"tok","payload":{"model":"m"}}"#.into(),
            Some(3),
        ).unwrap();
        assert_eq!(plan, r#"{"revision":5,"retire":true,"confirmation_payload":{"model":"m"},"confirmation_token":"tok"}"#);
        // Backwards revision: no store, no retire.
        let plan = canonical_note_event_plan(
            "session.updated".into(), Some("s1".into()),
            r#"{"revision":2}"#.into(), Some(3),
        ).unwrap();
        assert!(plan.contains(r#""revision":null"#));
        // session.info always stores; missing revision is a noop.
        let plan = canonical_note_event_plan(
            "session.info".into(), Some("s1".into()), r#"{"revision":1}"#.into(), Some(9),
        ).unwrap();
        assert!(plan.contains(r#""revision":1"#));
        let plan = canonical_note_event_plan(
            "session.updated".into(), None, r#"{"revision":5}"#.into(), None,
        ).unwrap();
        assert!(plan.contains(r#""revision":null"#));
        let rows = canonical_snapshot_prompts_plan(
            r#"{"session_id":"s1","execution_generation":7,"prompts":[{"kind":"approval","prompt_id":"p1"},{"kind":"other","prompt_id":"p2"},{"kind":"clarify","prompt_id":"p3","execution_generation":8},{"kind":"clarify"}]}"#.into(),
        ).unwrap();
        assert!(rows.contains(r#""id":"p1","kind":"approval","generation":7"#));
        assert!(rows.contains(r#""id":"p3","kind":"clarify","generation":8"#));
        assert!(!rows.contains("p2"));
        assert_eq!(
            canonical_prompt_event_plan("approval.request".into(), Some("s1".into()),
                r#"{"prompt_id":"p1","execution_generation":4}"#.into(), "null".into()).as_deref(),
            Some(r#"{"id":"p1","kind":"approval","generation":4}"#)
        );
        assert_eq!(
            canonical_prompt_event_plan("approval.request".into(), None,
                r#"{"prompt_id":"p1","execution_generation":4}"#.into(), "null".into()).as_deref(),
            Some("null")
        );
        assert_eq!(
            canonical_settle_prompt_id("clarify.settled".into(), r#"{"prompt_id":"p9"}"#.into()).as_deref(),
            Some("p9")
        );
        assert_eq!(
            canonical_settle_prompt_id("clarify.request".into(), r#"{"prompt_id":"p9"}"#.into()).as_deref(),
            Some("")
        );
    }

    #[test]
    fn mutation_prompt_failure_bot_plans_match_dart() {
        let mutations = r#"{"[\"o1\",\"model\",{}]":{"request_id":"r1"},"[\"o1\",\"rename\",{}]":{},"[\"o2\",\"model\",{}]":{}}"#;
        let plan = canonical_mutation_plan(mutations.into(), r#"["o1","model",{}]"#.into(), "o1".into(), Some(3), true, Some(7)).unwrap();
        assert_eq!(plan, r#"{"prune":["[\"o1\",\"rename\",{}]"],"action":"retained"}"#);
        let plan = canonical_mutation_plan("{}".into(), "k".into(), "o1".into(), None, true, Some(7)).unwrap();
        assert!(plan.contains(r#""action":"revision""#));
        let plan = canonical_mutation_plan("{}".into(), "k".into(), "o1".into(), Some(3), true, None).unwrap();
        assert!(plan.contains(r#""action":"generation""#));
        let plan = canonical_mutation_plan("{}".into(), "k".into(), "o1".into(), Some(3), false, None).unwrap();
        assert!(plan.contains(r#""action":"create""#));

        let prompts = r#"[{"id":"p1","kind":"approval","session_id":"s1","generation":7},{"id":"p2","kind":"clarify","session_id":"s1","generation":7}]"#;
        let gens = r#"{"s1":7}"#;
        assert_eq!(canonical_prompt_response_plan(prompts.into(), true, "null".into(), r#""s1""#.into(), gens.into()).as_deref(), Some(r#"{"id":"p1"}"#));
        // Named prompt of the wrong kind refuses; unknown generation refuses.
        assert_eq!(canonical_prompt_response_plan(prompts.into(), true, r#""p2""#.into(), "null".into(), gens.into()).as_deref(), Some(r#"{"id":null}"#));
        assert_eq!(canonical_prompt_response_plan(prompts.into(), true, r#""p1""#.into(), "null".into(), "{}".into()).as_deref(), Some(r#"{"id":null}"#));
        assert_eq!(canonical_prompt_response_plan(prompts.into(), true, r#""nope""#.into(), "null".into(), gens.into()).as_deref(), Some(r#"{"id":null}"#));

        let plan = canonical_failure_plan(Some("model".into()), r#"{"data":{"reason":"revision_conflict","revision":9}}"#.into(), Some(3)).unwrap();
        assert_eq!(plan, r#"{"apply":true,"revision":9}"#);
        let plan = canonical_failure_plan(Some("model".into()), r#"{"data":{}}"#.into(), Some(3)).unwrap();
        assert_eq!(plan, r#"{"apply":false,"revision":null}"#);
        let plan = canonical_failure_plan(None, r#"{"data":{"reason":"x","revision":9}}"#.into(), None).unwrap();
        assert_eq!(plan, r#"{"apply":false,"revision":null}"#);

        let shaped = canonical_bot_delivery(r#"{"message":"hi","from_profile":"prof","from_handle":"@bot1","from_connection":"conn1"}"#.into()).unwrap();
        assert_eq!(shaped, r#"{"message":"hi","author":{"id":"bot:conn1/prof","name":"bot1","is_bot":true}}"#);
        let stamped = canonical_bot_delivery("{\"message\":\"Message from \u{1f916} Bot (@bot1): hello\",\"from_profile\":\"prof\",\"from_handle\":\"bot1\",\"from_connection\":\"conn1\"}".into()).unwrap();
        assert!(stamped.contains("(@bot1@conn1): hello"), "{stamped}");
        assert_eq!(canonical_bot_delivery(r#"{"message":"hi"}"#.into()).as_deref(), Some(r#"{"message":"hi"}"#));
        assert_eq!(canonical_bot_delivery(r#"{"from_profile":"","from_handle":"x","a":1}"#.into()).as_deref(), Some(r#"{"a":1}"#));
    }

    #[test]
    fn forget_and_settle_map_plans_match_dart() {
        assert_eq!(
            canonical_forget_keys(
                r#"{"a":{"request_id":"r1"},"b":{"request_id":"r2"},"c":{}}"#.into(),
                r#"{"request_id":"r1"}"#.into()
            ).as_deref(),
            Some(r#"["a"]"#)
        );
        assert_eq!(
            canonical_forget_keys(r#"{"c":{}}"#.into(), "{}".into()).as_deref(),
            Some(r#"["c"]"#)
        );
        let wire = r#"{"operation":"model","session_id":"s1","payload":{"model":"m","confirm":"tok"}}"#;
        let key = canonical_confirmation_key(
            canonical_owner_key(r#""s1""#.into(), "null".into()).unwrap(),
            r#"{"model":"m","confirm":"tok"}"#.into(),
        ).unwrap();
        let tokens = serde_json::json!({key.clone(): "tok"}).to_string();
        assert_eq!(canonical_settle_confirmation_key(wire.into(), tokens).as_deref(), Some(key.as_str()));
        assert_eq!(canonical_settle_confirmation_key(r#"{"operation":"rename"}"#.into(), "{}".into()).as_deref(), Some(""));
    }

    #[test]
    fn prepare_plan_matches_dart() {
        let plan = canonical_prepare_plan("session.title".into(), r#"{"title":"x"}"#.into()).unwrap();
        assert!(plan.contains(r#""action":"mutate","operation":"rename","with_generation":false,"payload":{"title":"x"}"#), "{plan}");
        let plan = canonical_prepare_plan("session.branch".into(), r#"{"count":3}"#.into()).unwrap();
        assert!(plan.contains("refusal_message_not_saved"), "{plan}");
        let plan = canonical_prepare_plan("session.branch".into(), r#"{"name":"n","through_message_id":4,"parent_session_id":"p"}"#.into()).unwrap();
        assert!(plan.contains(r#""payload":{"title":"n","through_message_id":4}"#), "{plan}");
        assert!(plan.contains(r#""session":"p""#), "{plan}");
        let plan = canonical_prepare_plan("session.resume".into(), r#"{"lazy":true}"#.into()).unwrap();
        assert!(plan.contains(r#""action":"resume_strip""#), "{plan}");
        let plan = canonical_prepare_plan("prompt.submit".into(), "{}".into()).unwrap();
        assert!(plan.contains(r#""action":"submission_id""#), "{plan}");
        let plan = canonical_prepare_plan("sudo.respond".into(), "{}".into()).unwrap();
        assert!(plan.contains(r#""action":"refusal_method""#), "{plan}");
        let plan = canonical_prepare_plan("connectors.connect".into(), r#"{"owner":{"type":"session"}}"#.into()).unwrap();
        assert!(plan.contains(r#""action":"same""#), "{plan}");
        let plan = canonical_prepare_plan("config.set".into(), "{}".into()).unwrap();
        assert!(plan.contains(r#""action":"dart""#), "{plan}");
    }
}
