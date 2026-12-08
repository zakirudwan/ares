//! Retired preference and session search hit plans.
//!
//! SharedPreferences, session parsing and the Dart originals
//! stay in Dart as fallback. Only the removal decision and
//! the snippet/role trimming move.

/// Indices of retired keys present in the store, in order.
/// Declines with [-1] when the key list is not the known
/// retired set, so Dart keeps its original loop.
#[flutter_rust_bridge::frb(sync)]
pub fn retired_remove_plan(keys: Vec<String>, present: Vec<bool>) -> Vec<i32> {
    const KNOWN: [&str; 5] = [
        "app_update_last_check_v1",
        "app_update_etag_v1",
        "app_update_cached_release_v1",
        "app_update_skipped_version_v1",
        "app_update_check_on_launch_v1",
    ];
    if keys.len() != KNOWN.len() || present.len() != KNOWN.len() {
        return vec![-1];
    }
    if keys.iter().zip(KNOWN.iter()).any(|(k, known)| k != known) {
        return vec![-1];
    }
    present
        .iter()
        .enumerate()
        .filter(|(_, p)| **p)
        .map(|(i, _)| i as i32)
        .collect()
}

/// Trimmed snippet and role as [snippet, role], role empty
/// when absent or blank. Declines with an empty list on
/// non-ASCII input so Dart Unicode trim stays authoritative.
#[flutter_rust_bridge::frb(sync)]
pub fn search_hit_text_plan(snippet: String, role: String) -> Vec<String> {
    if !snippet.is_ascii() || !role.is_ascii() {
        return Vec::new();
    }
    vec![
        snippet.trim().to_string(),
        role.trim().to_string(),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retired_and_search_match_dart() {
        let keys: Vec<String> = [
            "app_update_last_check_v1",
            "app_update_etag_v1",
            "app_update_cached_release_v1",
            "app_update_skipped_version_v1",
            "app_update_check_on_launch_v1",
        ]
        .iter()
        .map(|s| s.to_string())
        .collect();
        assert_eq!(
            retired_remove_plan(keys.clone(), vec![true, false, true, false, false]),
            vec![0, 2]
        );
        assert_eq!(
            retired_remove_plan(keys, vec![false; 5]),
            Vec::<i32>::new()
        );
        assert_eq!(
            retired_remove_plan(vec!["x".into()], vec![true]),
            vec![-1]
        );
        assert_eq!(
            search_hit_text_plan("  hi ".into(), " user ".into()),
            vec!["hi".to_string(), "user".to_string()]
        );
        assert_eq!(
            search_hit_text_plan("".into(), "  ".into()),
            vec!["".to_string(), "".to_string()]
        );
        assert!(search_hit_text_plan("hé".into(), "".into()).is_empty());
    }
}
