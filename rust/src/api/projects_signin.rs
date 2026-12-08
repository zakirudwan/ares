//! Projects-repository view and gateway sign-in host decisions. Dart keeps
//! gateway/cache/objects/Uri parsing and originals as fallback. No secret
//! crosses into Rust; non-ASCII declines so Dart Unicode trim/lowercase
//! stays exact.

/// ProjectsView.isEmpty: no live and no archived projects.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_view_empty_code(projects: i32, archived: i32) -> i32 {
    i32::from(projects <= 0 && archived <= 0)
}

/// Index of the active project id, -1 when absent or no active id.
#[flutter_rust_bridge::frb(sync)]
pub fn projects_active_index(ids: Vec<String>, active_id: String, has_active: bool) -> i32 {
    if !has_active {
        return -1;
    }
    ids.iter()
        .position(|id| id == &active_id)
        .map_or(-1, |i| i as i32)
}

/// SpaceMigrationResult.isComplete.
#[flutter_rust_bridge::frb(sync)]
pub fn migration_complete_code(failures: i32, unlinked: i32) -> i32 {
    i32::from(failures <= 0 && unlinked == 0)
}

/// [projectsToCreate, sessionsToLink] from per-entry matched flags/counts;
/// ragged input declines as [-1, -1].
#[flutter_rust_bridge::frb(sync)]
pub fn migration_plan_counts(matched: Vec<bool>, session_counts: Vec<i32>) -> Vec<i32> {
    if matched.len() != session_counts.len() {
        return vec![-1, -1];
    }
    let create = matched.iter().filter(|m| !**m).count() as i32;
    let sessions: i32 = session_counts.iter().sum();
    vec![create, sessions]
}

/// GatewayUrl.port: explicit port, else scheme default.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_port_code(has_port: bool, port: i32, is_https: bool) -> i32 {
    if has_port {
        port
    } else if is_https {
        443
    } else {
        80
    }
}

/// GatewayUrl.isExposed given the private-host verdict.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_exposed_code(is_https: bool, is_private: bool) -> i32 {
    i32::from(!is_https && !is_private)
}

/// isPrivateHost: 1 private, 0 public, -1 decline (non-ASCII).
#[flutter_rust_bridge::frb(sync)]
pub fn private_host_code(host: String) -> i32 {
    if !host.is_ascii() {
        return -1;
    }
    let mut name = host.trim().to_ascii_lowercase();
    if let Some(rest) = name.strip_prefix('[') {
        name = rest.to_string();
    }
    if let Some(rest) = name.strip_suffix(']') {
        name = rest.to_string();
    }
    while name.ends_with('.') {
        name.pop();
    }
    const SUFFIXES: [&str; 6] = [
        ".ts.net",
        ".local",
        ".lan",
        ".home.arpa",
        ".internal",
        ".localhost",
    ];
    if name == "localhost"
        || SUFFIXES.iter().any(|s| name.ends_with(s))
        || (!name.contains('.') && !name.contains(':'))
    {
        return 1;
    }
    if name.contains(':') {
        return i32::from(
            name == "::1"
                || name.starts_with("fc")
                || name.starts_with("fd")
                || name.starts_with("fe80"),
        );
    }
    if name.contains(['x', 'X']) {
        return -1; // Dart int.tryParse accepts 0x hex; keep that in Dart.
    }
    let octets: Vec<Option<i64>> = name.split('.').map(|o| o.parse::<i64>().ok()).collect();
    if octets.len() != 4 || octets.iter().any(Option::is_none) {
        return 0;
    }
    let (a, b) = (octets[0].unwrap(), octets[1].unwrap());
    i32::from(
        a == 10
            || a == 127
            || (a == 172 && (16..=31).contains(&b))
            || (a == 192 && b == 168)
            || (a == 100 && (64..=127).contains(&b))
            || (a == 169 && b == 254),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn projects_decisions_match_dart() {
        assert_eq!(projects_view_empty_code(0, 0), 1);
        assert_eq!(projects_view_empty_code(1, 0), 0);
        assert_eq!(projects_view_empty_code(0, 2), 0);
        let ids = vec!["a".to_string(), "b".to_string()];
        assert_eq!(projects_active_index(ids.clone(), "b".into(), true), 1);
        assert_eq!(projects_active_index(ids.clone(), "z".into(), true), -1);
        assert_eq!(projects_active_index(ids, "a".into(), false), -1);
        assert_eq!(migration_complete_code(0, 0), 1);
        assert_eq!(migration_complete_code(1, 0), 0);
        assert_eq!(migration_complete_code(0, 3), 0);
        assert_eq!(
            migration_plan_counts(vec![true, false, false], vec![2, 3, 4]),
            vec![2, 9]
        );
        assert_eq!(migration_plan_counts(vec![true], vec![]), vec![-1, -1]);
    }

    #[test]
    fn signin_decisions_match_dart() {
        assert_eq!(gateway_port_code(true, 9119, false), 9119);
        assert_eq!(gateway_port_code(false, 0, true), 443);
        assert_eq!(gateway_port_code(false, 0, false), 80);
        assert_eq!(gateway_exposed_code(false, false), 1);
        assert_eq!(gateway_exposed_code(true, false), 0);
        assert_eq!(gateway_exposed_code(false, true), 0);
        for host in [
            "localhost",
            "box.local",
            "host",
            "[::1]",
            "fd00::1",
            "fe80::1",
            "10.0.0.5",
            "172.16.0.1",
            "192.168.1.1",
            "100.64.0.1",
            "169.254.0.1",
            "x.ts.net.",
        ] {
            assert_eq!(private_host_code(host.into()), 1, "{host}");
        }
        assert_eq!(private_host_code("example.com".into()), -1);
        for host in ["foo.org", "8.8.8.8", "172.32.0.1", "2001:db8::1"] {
            assert_eq!(private_host_code(host.into()), 0, "{host}");
        }
        assert_eq!(private_host_code("münchen.de".into()), -1);
    }
}
