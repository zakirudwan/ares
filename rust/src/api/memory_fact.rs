//! Saved-memory fact identity and truncation plans.
//!
//! Dart keeps the graph parsing, source enum, and the original
//! regex checks as fallback. Only the identity shape and the
//! code-point count move.

fn parse_identity(id: &str) -> Option<(&str, &str, bool)> {
    let rest = id.strip_prefix("memory:")?;
    let (source, rest) = rest.split_once(':')?;
    if source != "profile" && source != "memory" {
        return None;
    }
    let (index, fingerprint) = match rest.split_once(':') {
        Some((index, fingerprint)) => (index, Some(fingerprint)),
        None => (rest, None),
    };
    if index.is_empty() || !index.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let stable = match fingerprint {
        Some(fp) => {
            if fp.len() != 12
                || !fp
                    .bytes()
                    .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
            {
                return None;
            }
            true
        }
        None => false,
    };
    Some((source, index, stable))
}

/// Whether the id carries the fingerprint form that supports
/// expansion, mirroring the Dart regex plus full-match guard.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_fact_stable_identity(id: String) -> bool {
    parse_identity(&id).map(|(_, _, stable)| stable).unwrap_or(false)
}

/// Whether a graph card identity matches its source and index,
/// mirroring the Dart regex groups plus full-match guard.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_fact_identity_ok(id: String, source: String, index: i32) -> bool {
    match parse_identity(&id) {
        Some((id_source, id_index, _)) => {
            id_source == source && id_index == index.to_string()
        }
        None => false,
    }
}

/// Whether the body may be truncated at the learning-graph cap
/// of 1,200 code points (chars, not UTF-16 units).
#[flutter_rust_bridge::frb(sync)]
pub fn memory_fact_may_be_truncated(content: String) -> bool {
    content.chars().take(1200).count() >= 1200
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn memory_fact_plans_match_dart() {
        assert!(memory_fact_stable_identity(
            "memory:profile:0:0123456789ab".into()
        ));
        assert!(!memory_fact_stable_identity("memory:profile:0".into()));
        assert!(!memory_fact_stable_identity(
            "memory:profile:0:0123456789AB".into()
        ));
        assert!(!memory_fact_stable_identity(
            "memory:other:0:0123456789ab".into()
        ));
        assert!(!memory_fact_stable_identity(
            "memory:memory:1:0123456789ab\n".into()
        ));
        assert!(memory_fact_identity_ok(
            "memory:memory:12".into(),
            "memory".into(),
            12
        ));
        assert!(memory_fact_identity_ok(
            "memory:profile:3:abcdef012345".into(),
            "profile".into(),
            3
        ));
        assert!(!memory_fact_identity_ok(
            "memory:profile:03".into(),
            "profile".into(),
            3
        ));
        assert!(!memory_fact_identity_ok(
            "memory:profile:3".into(),
            "memory".into(),
            3
        ));
        assert!(!memory_fact_may_be_truncated("x".repeat(1199)));
        assert!(memory_fact_may_be_truncated("é".repeat(1200)));
        assert!(!memory_fact_may_be_truncated("😀".repeat(600)));
    }
}
