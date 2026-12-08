//! Boolean preference and auto-read ledger plans.
//!
//! SharedPreferences, notifiers and the ledger maps stay in
//! Dart with the original logic as fallback. Only the stored
//! value resolution and the claim decision move.

/// Resolve a stored bool: code 0 is false, 1 is true, any
/// other code (absent or wrong type) keeps the default.
#[flutter_rust_bridge::frb(sync)]
pub fn bool_pref_resolve(stored_code: i32, default_value: bool) -> bool {
    match stored_code {
        0 => false,
        1 => true,
        _ => default_value,
    }
}

/// Chats to evict oldest-first after inserting one chat:
/// the ledger keeps at most 64 chats.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_read_chat_evict(chats_after_insert: i32) -> i32 {
    (chats_after_insert - 64).max(0)
}

/// Auto-read claim plan as [code, trim]: code 0 means no
/// usable reply key, 1 means a key was already claimed
/// (Dart still records the keys, without trimming), 2 means
/// claim it and trim that many oldest replies past 64.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_read_claim_plan(spoken: Vec<String>, reply_keys: Vec<String>) -> Vec<i32> {
    let mut keys: Vec<&String> = Vec::new();
    for key in &reply_keys {
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    }
    if keys.is_empty() {
        return vec![0, 0];
    }
    if keys.iter().any(|key| spoken.contains(key)) {
        return vec![1, 0];
    }
    let mut total = spoken.len() as i32;
    for key in &keys {
        if !spoken.contains(key) {
            total += 1;
        }
    }
    vec![2, (total - 64).max(0)]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bool_prefs_match_dart() {
        assert!(!bool_pref_resolve(0, true));
        assert!(bool_pref_resolve(1, false));
        assert!(bool_pref_resolve(-1, true));
        assert!(!bool_pref_resolve(-1, false));
        assert_eq!(auto_read_chat_evict(64), 0);
        assert_eq!(auto_read_chat_evict(65), 1);
        let spoken = vec!["a".to_string()];
        assert_eq!(auto_read_claim_plan(spoken.clone(), vec![]), vec![0, 0]);
        assert_eq!(
            auto_read_claim_plan(spoken.clone(), vec!["".to_string()]),
            vec![0, 0]
        );
        assert_eq!(
            auto_read_claim_plan(spoken.clone(), vec!["a".to_string(), "b".to_string()]),
            vec![1, 0]
        );
        assert_eq!(
            auto_read_claim_plan(spoken, vec!["b".to_string(), "b".to_string()]),
            vec![2, 0]
        );
        let full: Vec<String> = (0..64).map(|i| i.to_string()).collect();
        assert_eq!(
            auto_read_claim_plan(full, vec!["new".to_string()]),
            vec![2, 1]
        );
    }
}
