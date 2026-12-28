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
    let term = query.trim();
    // byId: id and lineage root both resolve to a local row;
    // later rows overwrite earlier ones, root after id per row.
    // by_id is only read by the hit loop: skip building it
    // entirely when there are no hits. (Exact reserve was
    // benched and dropped: dense gate -25% not met, see
    // docs/bench/integrate57.txt fallback.)
    let build_by_id = !hit_ids.is_empty();
    let mut by_id: HashMap<&str, usize> = HashMap::new();
    let mut order: Vec<(i32, i32)> = Vec::new();
    let mut position: HashMap<&str, usize> = HashMap::new();
    // Borrowed position keys: inner fn (not closure) so the key
    // lifetime ties to local_ids/hit_ids; closure param lifetime
    // cannot escape into the invariant HashMap<&str, _>.
    fn upsert<'a>(
        position: &mut HashMap<&'a str, usize>,
        order: &mut Vec<(i32, i32)>,
        key: &'a str,
        pair: (i32, i32),
    ) {
        match position.get(key) {
            Some(&pos) => order[pos] = pair,
            None => {
                position.insert(key, order.len());
                order.push(pair);
            }
        }
    }
    for i in 0..n {
        if build_by_id {
            by_id.insert(local_ids[i].as_str(), i);
            if !local_lineage_roots[i].is_empty() {
                by_id.insert(local_lineage_roots[i].as_str(), i);
            }
        }
        let matched = local_fields[i * 4..i * 4 + 4]
            .iter()
            .any(|s| contains_ascii_ci(s, term));
        if matched {
            upsert(&mut position, &mut order, local_ids[i].as_str(), (0, i as i32));
        }
    }
    for (h, hit_id) in hit_ids.iter().enumerate() {
        let resolved = by_id
            .get(hit_id.as_str())
            .or_else(|| by_id.get(hit_lineage_roots[h].as_str()));
        match resolved {
            Some(&i) => {
                upsert(&mut position, &mut order, local_ids[i].as_str(), (1, h as i32));
            }
            None => upsert(&mut position, &mut order, hit_id, (1, h as i32)),
        }
    }
    order.iter().flat_map(|(kind, index)| [*kind, *index]).collect()
}

/// ASCII case-insensitive substring, zero alloc up to 256 bytes. Empty needle
/// matches (Dart contains('')); windows(0) would panic. Private
/// duplicate of the session_sources copy; keep in sync.
fn contains_ascii_ci(haystack: &str, needle: &str) -> bool {
    if needle.is_empty() {
        return true;
    }
    if haystack.len() > 256 {
        // Windows scan loses to memmem on long fields (bench
        // guardrail); alloc only on this path.
        return haystack
            .to_ascii_lowercase()
            .contains(&needle.to_ascii_lowercase());
    }
    haystack
        .as_bytes()
        .windows(needle.len())
        .any(|w| w.eq_ignore_ascii_case(needle.as_bytes()))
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

    #[test]
    fn session_search_ci_pins() {
        let rows = |q: &str, fields: Vec<&str>| {
            let n = fields.len() / 4;
            session_search_plan(
                q.into(),
                (0..n).map(|i| format!("id{i}")).collect(),
                vec![String::new(); n],
                fields.iter().map(|s| s.to_string()).collect(),
                vec![],
                vec![],
            )
        };
        // Mixed-case query and suffix, needle == haystack, overlap.
        assert_eq!(rows("FOO", vec!["xxFoO", "a", "p", "m"]), vec![0, 0]);
        assert_eq!(rows("foo", vec!["Foo", "a", "p", "m"]), vec![0, 0]);
        assert_eq!(rows("aa", vec!["aaa", "a", "p", "m"]), vec![0, 0]);
        // [a must not match {A (no |0x20 bit trick).
        assert_eq!(rows("[a", vec!["{A", "a", "p", "m"]), Vec::<i32>::new());
        // Needle longer than haystack; blank query matches all.
        assert_eq!(rows("foobar", vec!["foo", "a", "p", "m"]), Vec::<i32>::new());
        assert_eq!(
            rows(" \u{b} ", vec!["x", "a", "p", "m", "y", "b", "q", "m"]),
            vec![0, 0, 0, 1]
        );
        // Decline scan first: non-ASCII hit lineage declines whole.
        assert_eq!(
            session_search_plan(
                "x".into(),
                vec!["a".into()],
                vec!["".into()],
                vec!["x".into(), "a".into(), "p".into(), "m".into()],
                vec!["h".into()],
                vec!["á".into()],
            ),
            vec![-1]
        );
        // Duplicate local id: one entry, last index wins.
        assert_eq!(
            session_search_plan(
                "x".into(),
                vec!["a".into(), "a".into()],
                vec!["".into(), "".into()],
                vec![
                    "x".into(), "a".into(), "p".into(), "m".into(),
                    "x".into(), "a".into(), "p".into(), "m".into(),
                ],
                vec![],
                vec![],
            ),
            vec![0, 1]
        );
    }
    #[test]
    fn session_search_borrowed_position_overwrite() {
        // Pin A: resolved hit overwrites matched local in place;
        // two unknown hits (empty roots) append separately keyed
        // by hit_id, never collapsed by root.
        let plan = session_search_plan(
            "foo".into(),
            vec!["a".into(), "b".into()],
            vec!["".into(), "".into()],
            vec![
                "foo".into(), "a".into(), "p".into(), "m".into(),
                "foo".into(), "b".into(), "p".into(), "m".into(),
            ],
            vec!["a".into(), "x".into(), "y".into()],
            vec!["".into(), "".into(), "".into()],
        );
        assert_eq!(plan, vec![1, 0, 0, 1, 1, 1, 1, 2]);
    }

    #[test]
    fn session_search_precedence_pins() {
        // Pin B: decline ragged/empty/non-ASCII in each list.
        let base = |q: &str| session_search_plan(q.into(), vec!["a".into()],
            vec!["".into()], vec!["x".into(),"a".into(),"p".into(),"m".into()],
            vec![], vec![]);
        assert_eq!(base("x"), vec![0, 0]);
        assert_eq!(session_search_plan("x".into(), vec!["a".into()], vec![],
            vec!["x".into(),"a".into(),"p".into(),"m".into()], vec![], vec![]), vec![-1]);
        assert_eq!(session_search_plan("x".into(), vec!["".into()], vec!["".into()],
            vec!["x".into(),"a".into(),"p".into(),"m".into()], vec![], vec![]), vec![-1]);
        assert_eq!(session_search_plan("x".into(), vec!["a".into()], vec!["".into()],
            vec!["á".into(),"a".into(),"p".into(),"m".into()], vec![], vec![]), vec![-1]);
        assert_eq!(session_search_plan("x".into(), vec!["a".into()], vec!["".into()],
            vec!["x".into(),"a".into(),"p".into(),"m".into()],
            vec!["".into()], vec!["".into()]), vec![-1]);
        // by_id last row wins; resolve id before root; VT trim.
        assert_eq!(session_search_plan(" \u{b}foo\u{b} ".into(),
            vec!["a".into(), "b".into()], vec!["r".into(), "r".into()],
            vec!["foo".into(),"a".into(),"p".into(),"m".into(),
                 "foo".into(),"b".into(),"p".into(),"m".into()],
            vec!["r".into()], vec!["a".into()]), vec![0, 0, 1, 0]);
        // ASCII neighbours [a must not match {A; long field >256.
        assert_eq!(session_search_plan("[a".into(), vec!["a".into()], vec!["".into()],
            vec!["{A".into(),"a".into(),"p".into(),"m".into()], vec![], vec![]),
            Vec::<i32>::new());
        let long = format!("{}FOO", "x".repeat(300));
        assert_eq!(session_search_plan("foo".into(), vec!["a".into()], vec!["".into()],
            vec![long,"a".into(),"p".into(),"m".into()], vec![], vec![]), vec![0, 0]);
    }

    #[test]
    fn session_search_by_id_skip_pins() {
        // Hit kosong: dup-id tetap satu entry, index terakhir.
        assert_eq!(session_search_plan("foo".into(),
            vec!["a".into(),"a".into()], vec!["".into(),"".into()],
            vec!["foo".into(),"a".into(),"p".into(),"m".into(),
                 "foo".into(),"a".into(),"p".into(),"m".into()],
            vec![], vec![]), vec![0, 1]);
        // 1 local + 1 hit via root: hit overwrite di tempat.
        assert_eq!(session_search_plan("foo".into(),
            vec!["a".into()], vec!["r".into()],
            vec!["foo".into(),"a".into(),"p".into(),"m".into()],
            vec!["r".into()], vec!["".into()]), vec![1, 0]);
        // Root row1 menimpa id row0 (root sesudah id per row,
        // row terakhir menang): hit "a" resolve ke row1.
        assert_eq!(session_search_plan("foo".into(),
            vec!["a".into(),"b".into()], vec!["".into(),"a".into()],
            vec!["foo".into(),"a".into(),"p".into(),"m".into(),
                 "foo".into(),"b".into(),"p".into(),"m".into()],
            vec!["a".into()], vec!["".into()]), vec![0, 0, 1, 0]);
        // n=0 + hit unknown append.
        assert_eq!(session_search_plan("foo".into(),
            vec![], vec![], vec![],
            vec!["x".into()], vec!["".into()]), vec![1, 0]);
        // Decline tetap didahulukan walau hit kosong.
        assert_eq!(session_search_plan("á".into(),
            vec!["a".into()], vec!["".into()],
            vec!["foo".into(),"a".into(),"p".into(),"m".into()],
            vec![], vec![]), vec![-1]);
    }
}
