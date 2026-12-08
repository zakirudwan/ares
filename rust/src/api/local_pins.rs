//! Legacy device-only chat pin list decisions.
//!
//! Dart keeps SharedPreferences, write serialisation,
//! migration and the original logic as fallback. Plans
//! are ["1", ids...] or ["-1"] to decline.

/// Stored ids read back: empties dropped, duplicates
/// collapsed keeping first position (Dart set literal).
#[flutter_rust_bridge::frb(sync)]
pub fn pin_read_plan(ids: Vec<String>) -> Vec<String> {
    let mut out = vec!["1".to_string()];
    for id in ids {
        if !id.is_empty() && !out[1..].contains(&id) {
            out.push(id);
        }
    }
    out
}

/// Next pin list: a new pin leads, the id is removed
/// from its old position either way. Empty id declines
/// so Dart keeps throwing ArgumentError.
#[flutter_rust_bridge::frb(sync)]
pub fn pin_next_plan(
    current: Vec<String>,
    session_id: String,
    pinned: bool,
) -> Vec<String> {
    if session_id.is_empty() {
        return vec!["-1".to_string()];
    }
    let mut out = vec!["1".to_string()];
    if pinned {
        out.push(session_id.clone());
    }
    for id in current {
        if id != session_id {
            out.push(id);
        }
    }
    out
}

/// 1 when the next list differs from current (length
/// or any position), matching the Dart save guard.
#[flutter_rust_bridge::frb(sync)]
pub fn pin_changed_code(current: Vec<String>, next: Vec<String>) -> i32 {
    if current.len() != next.len()
        || current.iter().zip(next.iter()).any(|(a, b)| a != b)
    {
        1
    } else {
        0
    }
}

/// Keys to remove for a connection: base key first,
/// then stored keys under the profile prefix in stored
/// order, deduplicated (Dart set literal).
#[flutter_rust_bridge::frb(sync)]
pub fn pin_remove_keys_plan(
    keys: Vec<String>,
    base_key: String,
    profile_prefix: String,
) -> Vec<String> {
    let mut out = vec!["1".to_string(), base_key];
    for key in keys {
        if key.starts_with(&profile_prefix) && !out[1..].contains(&key) {
            out.push(key);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn read_next_changed() {
        assert_eq!(
            pin_read_plan(vec!["a".into(), "".into(), "a".into(), "b".into()]),
            vec!["1", "a", "b"]
        );
        assert_eq!(
            pin_next_plan(vec!["a".into(), "b".into()], "b".into(), true),
            vec!["1", "b", "a"]
        );
        assert_eq!(
            pin_next_plan(vec!["a".into()], "a".into(), false),
            vec!["1"]
        );
        assert_eq!(
            pin_next_plan(vec![], "".into(), true),
            vec!["-1"]
        );
        assert_eq!(
            pin_changed_code(vec!["a".into()], vec!["a".into()]),
            0
        );
        assert_eq!(
            pin_changed_code(vec!["a".into()], vec!["b".into()]),
            1
        );
    }

    #[test]
    fn remove_keys_base_then_profile() {
        assert_eq!(
            pin_remove_keys_plan(
                vec![
                    "local_chat_pins_v1_c::p1".into(),
                    "other".into(),
                    "local_chat_pins_v1_c".into(),
                ],
                "local_chat_pins_v1_c".into(),
                "local_chat_pins_v1_c::".into(),
            ),
            vec!["1", "local_chat_pins_v1_c", "local_chat_pins_v1_c::p1"]
        );
    }
}
