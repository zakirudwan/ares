//! Markdown link classification and plugin grant lookups.
//!
//! Dart keeps Uri parsing, url launching, grant state and the
//! original logic as fallback. Only the decisions move.

/// Link code: 1 web (http/https with host, no user info),
/// 2 contact (mailto/tel, no authority, non-blank path),
/// 0 inert, -1 decline (non-ASCII scheme/path, so Dart keeps
/// its Unicode trim semantics).
#[flutter_rust_bridge::frb(sync)]
pub fn markdown_link_code(
    scheme: String,
    host_empty: bool,
    user_info_empty: bool,
    has_authority: bool,
    path: String,
) -> i32 {
    if !scheme.is_ascii() || !path.is_ascii() {
        return -1;
    }
    if (scheme == "https" || scheme == "http") && !host_empty && user_info_empty {
        return 1;
    }
    if (scheme == "mailto" || scheme == "tel")
        && !has_authority
        && !path.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}' || c == '\u{c}').is_empty()
    {
        return 2;
    }
    0
}

/// Index of `id` in `ids`, or -1 when absent.
#[flutter_rust_bridge::frb(sync)]
pub fn plugin_index(ids: Vec<String>, id: String) -> i32 {
    match ids.iter().position(|candidate| candidate == &id) {
        Some(index) => index as i32,
        None => -1,
    }
}

/// Index of the first plugin whose directive matches `name`
/// and whose grant flag is set; -1 none, -2 ragged inputs
/// (Dart fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn plugin_shows_index(
    directives: Vec<String>,
    granted: Vec<bool>,
    name: String,
) -> i32 {
    if directives.len() != granted.len() {
        return -2;
    }
    for (index, directive) in directives.iter().enumerate() {
        if directive == &name && granted[index] {
            return index as i32;
        }
    }
    -1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn markdown_link_code_matches_dart() {
        assert_eq!(markdown_link_code("https".into(), false, true, true, "/x".into()), 1);
        assert_eq!(markdown_link_code("http".into(), false, true, true, "".into()), 1);
        assert_eq!(markdown_link_code("https".into(), true, true, true, "/x".into()), 0);
        assert_eq!(markdown_link_code("https".into(), false, false, true, "/x".into()), 0);
        assert_eq!(markdown_link_code("mailto".into(), true, true, false, "a@b.c".into()), 2);
        assert_eq!(markdown_link_code("tel".into(), true, true, false, "+61".into()), 2);
        assert_eq!(markdown_link_code("mailto".into(), true, true, false, "  ".into()), 0);
        assert_eq!(markdown_link_code("mailto".into(), false, true, true, "a@b.c".into()), 0);
        assert_eq!(markdown_link_code("file".into(), true, true, true, "/etc".into()), 0);
        assert_eq!(markdown_link_code("".into(), true, true, false, "rel".into()), 0);
        assert_eq!(markdown_link_code("mailto".into(), true, true, false, "é@b.c".into()), -1);
    }

    #[test]
    fn plugin_lookups_match_dart() {
        let ids = vec!["notes".to_string()];
        assert_eq!(plugin_index(ids.clone(), "notes".into()), 0);
        assert_eq!(plugin_index(ids, "other".into()), -1);
        assert_eq!(plugin_shows_index(vec!["notes".into()], vec![true], "notes".into()), 0);
        assert_eq!(plugin_shows_index(vec!["notes".into()], vec![false], "notes".into()), -1);
        assert_eq!(plugin_shows_index(vec!["notes".into()], vec![true], "x".into()), -1);
        assert_eq!(plugin_shows_index(vec!["notes".into()], vec![], "notes".into()), -2);
    }
}
