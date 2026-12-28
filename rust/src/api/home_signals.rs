//! Home turn-signal plan from `lib/core/utils/home_turn_signals.dart`.
//!
//! Journal snapshot objects and localized reason strings stay Dart;
//! Rust decides scope filtering, attention freshness, running
//! staleness, and attention-over-running. Dart computes the original
//! derivation and shadow-verifies this plan against it; the Dart
//! result is not a fallback. A native failure, or an empty or
//! mismatched plan, throws HomeTurnSignalsPlanError in Dart. Inputs
//! Dart cannot encode exactly (colliding reason strings, timestamps
//! beyond exact f64, unpaired-surrogate ids) decline before the call
//! and return the Dart result. An empty vec from here means malformed
//! parallel inputs and is treated as a mismatch, never a fallback.

use std::collections::HashMap;

/// Plan encoding: `["A-count", session_id, reason_code, ...,
/// "R-count", session_id, ...]`; reason 0 recovery failed,
/// 1 waiting input, 2 last turn failed. Status codes follow the Dart
/// enum order, -1 for null.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn home_turn_signals_plan(
    binding_identities: Vec<String>,
    binding_session_ids: Vec<String>,
    binding_in_scope: Vec<bool>,
    entry_binding_identities: Vec<String>,
    entry_status_codes: Vec<i32>,
    entry_has_failure: Vec<bool>,
    entry_updated_ms: Vec<f64>,
    now_ms: f64,
    stale_ms: f64,
) -> Vec<String> {
    if binding_session_ids.len() != binding_identities.len()
        || binding_in_scope.len() != binding_identities.len()
        || entry_status_codes.len() != entry_binding_identities.len()
        || entry_has_failure.len() != entry_binding_identities.len()
        || entry_updated_ms.len() != entry_binding_identities.len()
    {
        return Vec::new();
    }
    let mut session_for_binding: HashMap<&str, &str> = HashMap::new();
    for index in 0..binding_identities.len() {
        if binding_in_scope[index] {
            session_for_binding.insert(
                binding_identities[index].as_str(),
                binding_session_ids[index].as_str(),
            );
        }
    }
    let mut attention_order: Vec<&str> = Vec::new();
    let mut attention: HashMap<&str, (f64, i32)> = HashMap::new();
    let mut running: Vec<&str> = Vec::new();
    if !session_for_binding.is_empty() {
        for index in 0..entry_binding_identities.len() {
            let Some(session_id) =
                session_for_binding.get(entry_binding_identities[index].as_str())
            else {
                continue;
            };
            let session_id = *session_id;
            let status = entry_status_codes[index];
            let reason = if entry_has_failure[index] {
                Some(0)
            } else {
                match status {
                    2 => Some(1),
                    4 => Some(2),
                    _ => None,
                }
            };
            if let Some(reason) = reason {
                let updated = entry_updated_ms[index];
                match attention.get(session_id) {
                    None => {
                        attention_order.push(session_id);
                        attention.insert(session_id, (updated, reason));
                    }
                    Some((previous, _)) if updated >= *previous => {
                        attention.insert(session_id, (updated, reason));
                    }
                    Some(_) => {}
                }
                continue;
            }
            let in_flight = status == -1 || status == 0 || status == 1;
            if !in_flight {
                continue;
            }
            if now_ms - entry_updated_ms[index] > stale_ms {
                continue;
            }
            if !running.contains(&session_id) {
                running.push(session_id);
            }
        }
    }
    running.retain(|session_id| !attention.contains_key(session_id));
    let mut plan = vec![format!("A{}", attention_order.len())];
    for session_id in &attention_order {
        plan.push(session_id.to_string());
        plan.push(attention[session_id].1.to_string());
    }
    plan.push(format!("R{}", running.len()));
    plan.extend(running.iter().map(|session_id| session_id.to_string()));
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan() -> Vec<String> {
        home_turn_signals_plan(
            vec!["b1".into(), "b2".into(), "b3".into()],
            vec!["s1".into(), "s2".into(), "s3".into()],
            vec![true, true, false],
            vec!["b1".into(), "b1".into(), "b2".into(), "b3".into(), "bx".into()],
            vec![4, 2, 1, 1, 1],
            vec![false, false, false, false, false],
            vec![100.0, 200.0, 999_000.0, 999_000.0, 999_000.0],
            1_000_000.0,
            900_000.0,
        )
    }

    #[test]
    fn attention_freshest_wins_and_outranks_running() {
        // s1: failed then waiting (fresher) -> waiting. s2 running fresh.
        // s3 out of scope, bx unbound: ignored.
        assert_eq!(plan(), vec!["A1", "s1", "1", "R1", "s2"]);
    }

    #[test]
    fn stale_running_dropped_failure_outranks_status() {
        let result = home_turn_signals_plan(
            vec!["b1".into(), "b2".into()],
            vec!["s1".into(), "s2".into()],
            vec![true, true],
            vec!["b1".into(), "b2".into()],
            vec![1, 3],
            vec![false, true],
            vec![0.0, 0.0],
            1_000_000.0,
            900_000.0,
        );
        assert_eq!(result, vec!["A1", "s2", "0", "R0"]);
    }
}
