//! Workspace discovery decisions.
//!
//! Dart keeps RPC, payload maps, filter objects and the original
//! logic as fallback. Only canonical-path, under-root, shows and
//! scan-policy path decisions move. Non-ASCII paths decline so
//! Dart Unicode trim semantics stay exact.

fn is_ascii_ws(c: char) -> bool {
    matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r')
}

/// 1 canonical absolute server spelling, 0 not, -1 decline
/// (non-ASCII input, Dart original decides).
#[flutter_rust_bridge::frb(sync)]
pub fn canonical_path_code(path: String) -> i32 {
    if !path.is_ascii() {
        return -1;
    }
    let bytes = path.as_bytes();
    if path.is_empty()
        || path.starts_with(is_ascii_ws)
        || path.ends_with(is_ascii_ws)
        || bytes.iter().any(|b| *b <= 0x1f || *b == 0x7f)
        || bytes.windows(3).any(|w| {
            w[0] == b'%'
                && (w[1] as char).is_ascii_hexdigit()
                && (w[2] as char).is_ascii_hexdigit()
        })
    {
        return 0;
    }
    let drive = bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/');
    let unc = path.starts_with("\\\\");
    if !drive && !unc && !path.starts_with('/') {
        return 0;
    }
    if path.starts_with("//") || path.starts_with("\\\\?\\") || path.starts_with("\\\\.\\") {
        return 0;
    }
    let components: Vec<&str> = if drive || unc {
        path.split(['\\', '/']).collect()
    } else {
        path.split('/').collect()
    };
    if unc
        && (components.len() < 4 || components[2].is_empty() || components[3].is_empty())
    {
        return 0;
    }
    let rest = &components[if unc { 2 } else { 1 }..];
    if rest.len() == 1 && rest[0].is_empty() {
        return 1;
    }
    if rest
        .iter()
        .all(|part| !part.is_empty() && *part != "." && *part != "..")
    {
        1
    } else {
        0
    }
}

/// 1 when path is root itself or under it, component-boundary exact.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_under_code(path: String, root: String) -> i32 {
    let (path, root) = if !root.starts_with('/') {
        if path.starts_with('/') {
            return 0;
        }
        (path.replace('\\', "/"), root.replace('\\', "/"))
    } else {
        (path, root)
    };
    if path == root
        || path.starts_with(&if root.ends_with('/') {
            root.clone()
        } else {
            format!("{root}/")
        })
    {
        1
    } else {
        0
    }
}

/// 1 when filters show path: not hidden, under some root (or no
/// roots), and under no exclusion.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_shows_code(
    path: String,
    roots: Vec<String>,
    exclusions: Vec<String>,
    hidden: Vec<String>,
) -> i32 {
    if hidden.iter().any(|item| item == &path) {
        return 0;
    }
    if !roots.is_empty()
        && !roots
            .iter()
            .any(|root| discovery_under_code(path.clone(), root.clone()) == 1)
    {
        return 0;
    }
    if exclusions
        .iter()
        .any(|root| discovery_under_code(path.clone(), root.clone()) == 1)
    {
        return 0;
    }
    1
}

/// 1 when a scan-policy path is non-empty with no control chars.
#[flutter_rust_bridge::frb(sync)]
pub fn discovery_policy_path_code(path: String) -> i32 {
    if !path.is_empty()
        && !path
            .chars()
            .any(|c| (c as u32) <= 0x1f || (c as u32) == 0x7f)
    {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn discovery_decisions() {
        assert_eq!(canonical_path_code("/src/lib".into()), 1);
        assert_eq!(canonical_path_code("/".into()), 1);
        assert_eq!(canonical_path_code("src/lib".into()), 0);
        assert_eq!(canonical_path_code("/src/../etc".into()), 0);
        assert_eq!(canonical_path_code("/src//lib".into()), 0);
        assert_eq!(canonical_path_code("//src/lib".into()), 0);
        assert_eq!(canonical_path_code("/src/%2e%2e".into()), 0);
        assert_eq!(canonical_path_code(" /src".into()), 0);
        assert_eq!(canonical_path_code("C:\\src\\lib".into()), 1);
        assert_eq!(canonical_path_code("C:/".into()), 1);
        assert_eq!(canonical_path_code("\\\\host\\share\\dir".into()), 1);
        assert_eq!(canonical_path_code("\\\\host".into()), 0);
        assert_eq!(canonical_path_code("\\\\?\\C:\\src".into()), 0);
        assert_eq!(canonical_path_code("/caf\u{e9}".into()), -1);
        assert_eq!(discovery_under_code("/src/lib2".into(), "/src/lib".into()), 0);
        assert_eq!(discovery_under_code("/src/lib/x".into(), "/src/lib".into()), 1);
        assert_eq!(discovery_under_code("/src/lib".into(), "/src/lib/".into()), 0);
        assert_eq!(discovery_under_code("a\\b".into(), "a".into()), 1);
        assert_eq!(discovery_under_code("/a".into(), "a".into()), 0);
        assert_eq!(
            discovery_shows_code(
                "/src/lib".into(),
                vec!["/src".into()],
                vec!["/src/lib".into()],
                vec![],
            ),
            0
        );
        assert_eq!(
            discovery_shows_code("/src/lib".into(), vec![], vec![], vec!["/src/lib".into()]),
            0
        );
        assert_eq!(
            discovery_shows_code("/src/lib".into(), vec![], vec![], vec![]),
            1
        );
        assert_eq!(discovery_policy_path_code("/src".into()), 1);
        assert_eq!(discovery_policy_path_code("".into()), 0);
        assert_eq!(discovery_policy_path_code("/sr\u{7}c".into()), 0);
    }
}
