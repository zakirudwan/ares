//! Companion draft cleaning and session search projection plans.
//!
//! Dart keeps the notifier, text controller, session objects, and
//! the original logic as fallback. Only the decisions move.

use std::collections::HashMap;

/// Dart `CompanionDraft.offer` cleaning: drop control characters
/// other than newline and tab, trim, reject empty or over 2000
/// UTF-16 units by returning an empty string. Non-ASCII input
/// declines with None so Dart keeps Unicode trim semantics.
#[flutter_rust_bridge::frb(sync)]
pub fn companion_clean_plan(text: String) -> Option<String> {
    if !text.is_ascii() {
        return None;
    }
    let cleaned: String = text
        .chars()
        .filter(|c| *c == '\n' || *c == '\t' || (*c >= ' ' && *c != '\u{7f}'))
        .collect();
    let cleaned = cleaned.trim();
    if cleaned.is_empty() || cleaned.len() > 2000 {
        return Some(String::new());
    }
    Some(cleaned.to_string())
}

/// Dart `projectSessionSearch` plan as flat pairs of source kind
/// and index: kind 0 is a local row match, kind 1 is a full-text
/// hit whose snippet and role Dart keeps. A single -1 declines
/// to Dart on non-ASCII input or ragged parallel lists.
///
/// Local fields arrive flattened four per row in Dart order
/// (title, id, preview, model). Empty lineage strings mean null.
/// Map insertion order matches Dart: overwriting a matched id
/// keeps its first position.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn session_search_plan(
    query: String,
    local_ids: Vec<String>,
    local_lineage_roots: Vec<String>,
    local_fields: Vec<String>,
    hit_ids: Vec<String>,
    hit_lineage_roots: Vec<String>,
) -> Vec<i32> {
    let n = local_ids.len();
    if local_lineage_roots.len() != n
        || local_fields.len() != n * 4
        || hit_lineage_roots.len() != hit_ids.len()
    {
        return vec![-1];
    }
    if local_ids.iter().any(|s| s.is_empty()) || hit_ids.iter().any(|s| s.is_empty()) {
        return vec![-1];
    }
    let ascii = query.is_ascii()
        && local_ids.iter().all(|s| s.is_ascii())
        && local_lineage_roots.iter().all(|s| s.is_ascii())
        && local_fields.iter().all(|s| s.is_ascii())
        && hit_ids.iter().all(|s| s.is_ascii())
        && hit_lineage_roots.iter().all(|s| s.is_ascii());
    if !ascii {
        return vec![-1];
    }
    let term = query.trim().to_ascii_lowercase();
    // byId: id and lineage root both resolve to a local row;
    // later rows overwrite earlier ones, root after id per row.
    let mut by_id: HashMap<&str, usize> = HashMap::new();
    let mut order: Vec<(i32, i32)> = Vec::new();
    let mut position: HashMap<String, usize> = HashMap::new();
    let mut upsert = |order: &mut Vec<(i32, i32)>, key: &str, pair: (i32, i32)| {
        match position.get(key) {
            Some(&pos) => order[pos] = pair,
            None => {
                position.insert(key.to_string(), order.len());
                order.push(pair);
            }
        }
    };
    for i in 0..n {
        by_id.insert(local_ids[i].as_str(), i);
        if !local_lineage_roots[i].is_empty() {
            by_id.insert(local_lineage_roots[i].as_str(), i);
        }
        let matched = local_fields[i * 4..i * 4 + 4]
            .iter()
            .any(|s| s.to_ascii_lowercase().contains(&term));
        if matched {
            let key = local_ids[i].clone();
            upsert(&mut order, &key, (0, i as i32));
        }
    }
    for (h, hit_id) in hit_ids.iter().enumerate() {
        let resolved = by_id
            .get(hit_id.as_str())
            .or_else(|| by_id.get(hit_lineage_roots[h].as_str()));
        match resolved {
            Some(&i) => {
                let key = local_ids[i].clone();
                upsert(&mut order, &key, (1, h as i32));
            }
            None => upsert(&mut order, hit_id, (1, h as i32)),
        }
    }
    order.iter().flat_map(|(kind, index)| [*kind, *index]).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn companion_clean_matches_dart() {
        assert_eq!(
            companion_clean_plan("  hi\u{1}\u{7f} there\t\n".into()),
            Some("hi there".into())
        );
        assert_eq!(companion_clean_plan("\u{2}\u{3}".into()), Some(String::new()));
        assert_eq!(
            companion_clean_plan("a".repeat(2001)),
            Some(String::new())
        );
        assert_eq!(companion_clean_plan("halo á".into()), None);
    }

    #[test]
    fn session_search_matches_dart() {
        let plan = session_search_plan(
            " Foo ".into(),
            vec!["a".into(), "b".into()],
            vec!["root-a".into(), "".into()],
            vec![
                "x".into(),
                "a".into(),
                "has foo".into(),
                "m".into(),
                "y".into(),
                "b".into(),
                "z".into(),
                "m".into(),
            ],
            vec!["root-a".into(), "c".into()],
            vec!["".into(), "".into()],
        );
        // a matched locally, then hit 0 overwrites it in place;
        // hit c appends.
        assert_eq!(plan, vec![1, 0, 1, 1]);
        assert_eq!(
            session_search_plan(
                "á".into(),
                vec![],
                vec![],
                vec![],
                vec![],
                vec![]
            ),
            vec![-1]
        );
    }
}
