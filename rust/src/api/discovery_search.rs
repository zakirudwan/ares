//! Project-folder discovery and session-search decisions. Dart keeps HTTP,
//! maps, objects, l10n and originals as fallback.

fn edge_non_ascii(s: &str) -> bool {
    s.chars().next().is_some_and(|c| !c.is_ascii())
        || s.chars().next_back().is_some_and(|c| !c.is_ascii())
}

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

fn trim_trailing_slash(path: &str) -> &str {
    let bytes = path.as_bytes();
    let mut end = bytes.len();
    while end > 1 && matches!(bytes[end - 1], b'/' | b'\\') {
        end -= 1;
    }
    &path[..end]
}

/// Discovery HTTP failure: 1 unsupported (401/403/404/405/501), 2 failed.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_status_code(status: i32) -> i32 {
    if matches!(status, 401 | 403 | 404 | 405 | 501) {
        1
    } else {
        2
    }
}

/// 1 keep a directory entry, 0 skip (not a directory, empty or dot name).
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_entry_code(is_directory: bool, name: String) -> i32 {
    i32::from(is_directory && !name.is_empty() && !name.starts_with('.'))
}

/// Entry path: ["1", path], or ["0"] decline edge non-ASCII so Dart trim
/// stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_path_plan(root: String, name: String, entry_path: String) -> Vec<String> {
    if edge_non_ascii(&entry_path) {
        return vec!["0".to_string()];
    }
    let trimmed = trim_ascii(&entry_path);
    let path = if trimmed.is_empty() {
        format!("{root}/{name}")
    } else {
        trimmed.to_string()
    };
    vec!["1".to_string(), path]
}

/// Claimed-path key: ["1", key], ["0"] empty, ["-1"] decline edge
/// non-ASCII so Dart trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_normalize_plan(path: String) -> Vec<String> {
    if edge_non_ascii(&path) {
        return vec!["-1".to_string()];
    }
    let trimmed = trim_ascii(&path);
    if trimmed.is_empty() {
        return vec!["0".to_string()];
    }
    vec!["1".to_string(), trim_trailing_slash(trimmed).to_string()]
}

/// Sort indices by lowercased name; [-1] decline non-ASCII (Unicode
/// lowercase) or a tie (Dart sort is unstable).
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_sort_plan(mut names: Vec<String>) -> Vec<i32> {
    if names.iter().any(|n| !n.is_ascii()) {
        return vec![-1];
    }
    for name in &mut names {
        name.make_ascii_lowercase();
    }
    let mut idx: Vec<i32> = (0..names.len() as i32).collect();
    idx.sort_by(|&a, &b| names[a as usize].cmp(&names[b as usize]));
    if idx
        .windows(2)
        .any(|w| names[w[0] as usize] == names[w[1] as usize])
    {
        return vec![-1];
    }
    idx
}

/// Strip one trailing slash from a base URL, exactly as Dart does.
#[flutter_rust_bridge::frb(sync)]
pub fn search_base_url(base: String) -> String {
    base.strip_suffix('/').unwrap_or(&base).to_string()
}

/// Trimmed query: ["1", query], ["0"] blank, ["-1"] decline edge
/// non-ASCII so Dart trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn search_query_plan(query: String) -> Vec<String> {
    if edge_non_ascii(&query) {
        return vec!["-1".to_string()];
    }
    let trimmed = trim_ascii(&query);
    if trimmed.is_empty() {
        return vec!["0".to_string()];
    }
    vec!["1".to_string(), trimmed.to_string()]
}

/// Clamp a search limit to 1..=100.
#[flutter_rust_bridge::frb(sync)]
pub fn search_limit_code(limit: f64) -> i32 {
    if limit.is_nan() {
        return -1;
    }
    limit.clamp(1.0, 100.0) as i32
}

/// Response status: 0 ok, 1 credentials, 2 not supported, 3 redirect,
/// 4 other HTTP failure.
#[flutter_rust_bridge::frb(sync)]
pub fn search_status_code(status: i32) -> i32 {
    match status {
        200 => 0,
        401 | 403 => 1,
        404 | 405 | 501 => 2,
        300..=399 => 3,
        _ => 4,
    }
}

/// Results gate: 0 ok, 1 too many, 2 unexpected shape/profile/echo.
/// Too-many is reported first, as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn search_results_gate_code(
    is_list: bool,
    length: f64,
    limit: f64,
    wrong_profile: bool,
    echo_mismatch: bool,
) -> i32 {
    if is_list && length > limit {
        return 1;
    }
    if !is_list || wrong_profile || echo_mismatch {
        return 2;
    }
    0
}

/// One result row: 0 ok, 1 unexpected, -1 decline edge non-ASCII id so
/// Dart trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn search_row_code(
    id: String,
    id_is_string: bool,
    wrong_profile: bool,
    alt_id_is_string: bool,
    session_id_present: bool,
    ids_equal: bool,
) -> i32 {
    if id_is_string && edge_non_ascii(&id) {
        return -1;
    }
    let bad = wrong_profile
        || !id_is_string
        || trim_ascii(&id).is_empty()
        || (alt_id_is_string && session_id_present && !ids_equal);
    i32::from(bad)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn discovery_decisions() {
        assert_eq!(discovery_status_code(404), 1);
        assert_eq!(discovery_status_code(500), 2);
        assert_eq!(discovery_entry_code(true, "app".into()), 1);
        assert_eq!(discovery_entry_code(true, ".hidden".into()), 0);
        assert_eq!(discovery_entry_code(false, "app".into()), 0);
        assert_eq!(
            discovery_path_plan("/root".into(), "app".into(), "  ".into()),
            ["1", "/root/app"]
        );
        assert_eq!(
            discovery_path_plan("/root".into(), "app".into(), " /x/app ".into()),
            ["1", "/x/app"]
        );
        assert_eq!(
            discovery_normalize_plan(" /x/app// ".into()),
            ["1", "/x/app"]
        );
        assert_eq!(discovery_normalize_plan("/".into()), ["1", "/"]);
        assert_eq!(discovery_normalize_plan("  ".into()), ["0"]);
        assert_eq!(
            discovery_sort_plan(vec!["beta".into(), "Alpha".into()]),
            [1, 0]
        );
        assert_eq!(
            discovery_sort_plan(vec!["a".into(), "A".into()]),
            [-1]
        );
        // Pin in-place lowercase: ASCII order alone would keep B first.
        assert_eq!(discovery_sort_plan(vec!["B".into(), "a".into()]), [1, 0]);
        assert_eq!(
            discovery_sort_plan(vec!["Zebra".into(), "apple".into(), "Mango".into()]),
            [1, 2, 0]
        );
        assert_eq!(
            discovery_sort_plan(vec!["\u{c4}pfel".into(), "apple".into()]),
            [-1]
        );
        assert_eq!(discovery_sort_plan(vec![]), Vec::<i32>::new());
        assert_eq!(discovery_sort_plan(vec!["Only".into()]), [0]);
    }

    #[test]
    fn search_decisions() {
        assert_eq!(search_base_url("https://h/".into()), "https://h");
        assert_eq!(search_base_url("https://h//".into()), "https://h/");
        assert_eq!(search_query_plan("  hi ".into()), ["1", "hi"]);
        assert_eq!(search_query_plan(" ".into()), ["0"]);
        assert_eq!(search_limit_code(0.0), 1);
        assert_eq!(search_limit_code(500.0), 100);
        assert_eq!(search_status_code(200), 0);
        assert_eq!(search_status_code(403), 1);
        assert_eq!(search_status_code(501), 2);
        assert_eq!(search_status_code(302), 3);
        assert_eq!(search_status_code(500), 4);
        assert_eq!(search_results_gate_code(true, 21.0, 20.0, true, true), 1);
        assert_eq!(search_results_gate_code(false, 0.0, 20.0, false, false), 2);
        assert_eq!(search_results_gate_code(true, 2.0, 20.0, false, false), 0);
        assert_eq!(
            search_row_code("s1".into(), true, false, true, true, true),
            0
        );
        assert_eq!(
            search_row_code(" ".into(), true, false, false, false, false),
            1
        );
        assert_eq!(
            search_row_code("s1".into(), true, false, true, true, false),
            1
        );
    }
}
