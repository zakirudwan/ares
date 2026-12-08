//! Windows toast ledger revocation plan.
//!
//! SharedPreferences, serialization queue and the Dart
//! original stay in Dart as fallback. Only the decision
//! of which ledger rows to remove moves.

/// Indices of rows to remove, or [-1] to decline.
/// Row kinds: 0 = not a map (always removed),
/// 1 = map whose target is a map with a string
/// connection (connections[i] holds it),
/// 2 = anything else (kept). Declines on ragged
/// input or non-ASCII ids so Dart set semantics
/// stay authoritative.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_revoke_plan(
    row_kinds: Vec<i32>,
    connections: Vec<String>,
    changed: Vec<String>,
) -> Vec<i32> {
    if row_kinds.len() != connections.len()
        || connections.iter().any(|c| !c.is_ascii())
        || changed.iter().any(|c| !c.is_ascii())
    {
        return vec![-1];
    }
    let mut out = Vec::new();
    for (i, kind) in row_kinds.iter().enumerate() {
        let remove = match kind {
            0 => true,
            1 => changed.iter().any(|c| c == &connections[i]),
            2 => false,
            _ => return vec![-1],
        };
        if remove {
            out.push(i as i32);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toast_revoke_matches_dart() {
        let kinds = vec![0, 1, 1, 2];
        let conns = vec![
            String::new(),
            "a".into(),
            "b".into(),
            String::new(),
        ];
        assert_eq!(
            toast_revoke_plan(kinds.clone(), conns.clone(), vec!["a".into()]),
            vec![0, 1]
        );
        assert_eq!(
            toast_revoke_plan(kinds.clone(), conns.clone(), vec![]),
            vec![0]
        );
        assert_eq!(
            toast_revoke_plan(kinds, conns, vec!["pé".into()]),
            vec![-1]
        );
        assert_eq!(toast_revoke_plan(vec![9], vec![String::new()], vec![]), vec![-1]);
        assert_eq!(toast_revoke_plan(vec![1], vec![], vec![]), vec![-1]);
    }
}
