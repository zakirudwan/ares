//! LAN discovery and device-terminal decisions. Dart keeps sockets, HTTP,
//! processes, SSH, objects and originals as fallback. Passwords and other
//! secret values never cross into Rust; only presence booleans do.

fn edge_non_ascii(s: &str) -> bool {
    s.chars().next().is_some_and(|c| !c.is_ascii())
        || s.chars().next_back().is_some_and(|c| !c.is_ascii())
}

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

/// 1 when every discovery limit is inside the Dart constructor bounds.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_limits_code(
    port: i32,
    concurrency: i32,
    max_hosts: i32,
    probe_micros: f64,
    scan_micros: f64,
    extra_ports: Vec<i32>,
    extra_target_ports: Vec<i32>,
) -> i32 {
    let valid = (1..=65535).contains(&port)
        && (1..=64).contains(&concurrency)
        && (1..=1016).contains(&max_hosts)
        && probe_micros > 0.0
        && scan_micros > 0.0
        && extra_ports.len() <= 3
        && extra_ports.iter().all(|p| (1..=65535).contains(p))
        && extra_target_ports.len() <= 32
        && extra_target_ports.iter().all(|p| (1..=65535).contains(p));
    i32::from(valid)
}

/// Dashboard extra ports: the main port removed, duplicates collapsed,
/// first-seen order kept (Dart `where(...).toSet().toList()`).
#[flutter_rust_bridge::frb(sync)]
pub fn lan_dashboard_ports(port: i32, extra_ports: Vec<i32>) -> Vec<i32> {
    let mut out: Vec<i32> = Vec::new();
    for p in extra_ports {
        if p != port && !out.contains(&p) {
            out.push(p);
        }
    }
    out
}

/// Dashboard scan timeout seconds: a second port doubles the sweep.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_dashboard_timeout(extra_empty: bool) -> i32 {
    if extra_empty { 30 } else { 50 }
}

/// Candidate hosts from encoded addresses. Each row is
/// `kind|loopback|multicast|b0,b1,b2,b3|address` with kind 4 or 6.
/// ["-1"] declines ragged rows so the Dart original decides.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_candidate_hosts(max_hosts: i32, rows: Vec<String>) -> Vec<String> {
    if max_hosts < 0 {
        return vec!["-1".to_string()];
    }
    let cap = max_hosts as usize;
    let mut hosts: Vec<String> = Vec::new();
    let mut prefixes: Vec<String> = Vec::new();
    for row in rows {
        let parts: Vec<&str> = row.split('|').collect();
        if parts.len() != 5 {
            return vec!["-1".to_string()];
        }
        let (kind, loopback, multicast) = (parts[0], parts[1] == "1", parts[2] == "1");
        if loopback || multicast {
            continue;
        }
        if kind == "4" {
            let bytes: Vec<i32> = parts[3]
                .split(',')
                .map(|b| b.parse::<i32>().unwrap_or(-1))
                .collect();
            if bytes.len() != 4 || bytes.iter().any(|b| !(0..=255).contains(b)) {
                return vec!["-1".to_string()];
            }
            let private = bytes[0] == 10
                || (bytes[0] == 172 && (16..=31).contains(&bytes[1]))
                || (bytes[0] == 192 && bytes[1] == 168)
                || (bytes[0] == 169 && bytes[1] == 254);
            if !private {
                continue;
            }
            let prefix = format!("{}.{}.{}", bytes[0], bytes[1], bytes[2]);
            if prefixes.contains(&prefix) {
                continue;
            }
            prefixes.push(prefix.clone());
            for i in 1..255 {
                if hosts.len() >= cap {
                    break;
                }
                let host = format!("{prefix}.{i}");
                if !hosts.contains(&host) {
                    hosts.push(host);
                }
            }
        } else if kind == "6" {
            let bytes: Vec<i32> = parts[3]
                .split(',')
                .map(|b| b.parse::<i32>().unwrap_or(-1))
                .collect();
            if bytes.len() != 16 || bytes.iter().any(|b| !(0..=255).contains(b)) {
                return vec!["-1".to_string()];
            }
            if bytes.iter().any(|b| *b != 0) && !hosts.contains(&parts[4].to_string()) {
                hosts.push(parts[4].to_string());
            }
        } else {
            return vec!["-1".to_string()];
        }
        if hosts.len() >= cap {
            break;
        }
    }
    hosts
}

// Borrowed case-insensitive dedup key: hash lowercase bytes, compare
// with eq_ignore_ascii_case. Zero allocation per candidate (the old
// Vec<String> linear scan allocated a lowercase key per candidate).
#[derive(Clone, Copy)]
struct CiKey<'a>(&'a str, i32);

impl std::hash::Hash for CiKey<'_> {
    fn hash<H: std::hash::Hasher>(&self, state: &mut H) {
        self.1.hash(state);
        for b in self.0.bytes() {
            state.write_u8(b.to_ascii_lowercase());
        }
        state.write_u8(0xff);
    }
}

impl PartialEq for CiKey<'_> {
    fn eq(&self, other: &Self) -> bool {
        self.1 == other.1 && self.0.eq_ignore_ascii_case(other.0)
    }
}

impl Eq for CiKey<'_> {}

// Small candidate sets scan borrowed keys linearly (HashSet setup and
// SipHash cost more than the scan there); large sets hash.
enum Seen<'a> {
    Small(Vec<CiKey<'a>>),
    Large(std::collections::HashSet<CiKey<'a>>),
}

fn add_target<'a>(seen: &mut Seen<'a>, out: &mut Vec<String>, host: &'a str, p: i32) {
    let key = CiKey(host, p);
    let fresh = match seen {
        Seen::Small(keys) => {
            if keys.contains(&key) {
                false
            } else {
                keys.push(key);
                true
            }
        }
        Seen::Large(keys) => keys.insert(key),
    };
    if fresh {
        out.push(format!("{host}|{p}"));
    }
}

/// Candidate targets as `host|port`: extra targets first, then the sweep
/// on each distinct port in order, deduplicated by lowercase host and
/// port. ["-1"] declines a non-ASCII host so Dart lowercase stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_candidate_targets(
    extra_hosts: Vec<String>,
    extra_target_ports: Vec<i32>,
    port: i32,
    extra_ports: Vec<i32>,
    hosts: Vec<String>,
) -> Vec<String> {
    if extra_hosts.len() != extra_target_ports.len()
        || extra_hosts.iter().chain(hosts.iter()).any(|h| !h.is_ascii())
    {
        return vec!["-1".to_string()];
    }
    let mut ports: Vec<i32> = Vec::new();
    for p in std::iter::once(port).chain(extra_ports) {
        if !ports.contains(&p) {
            ports.push(p);
        }
    }
    let candidates = extra_hosts.len().saturating_add(ports.len().saturating_mul(hosts.len()));
    let mut seen = if candidates <= 128 {
        Seen::Small(Vec::new())
    } else {
        Seen::Large(std::collections::HashSet::new())
    };
    let mut out: Vec<String> = Vec::new();
    for (host, p) in extra_hosts.iter().zip(extra_target_ports.iter()) {
        add_target(&mut seen, &mut out, host, *p);
    }
    for p in ports {
        for host in &hosts {
            add_target(&mut seen, &mut out, host, p);
        }
    }
    out
}

/// Found-server sort indices by host then port. [-1] declines a
/// non-ASCII host or a full tie (Dart sort is not stable).
#[flutter_rust_bridge::frb(sync)]
pub fn lan_sort_indices(hosts: Vec<String>, ports: Vec<i32>) -> Vec<i32> {
    if hosts.len() != ports.len() || hosts.iter().any(|h| !h.is_ascii()) {
        return vec![-1];
    }
    let mut indices: Vec<i32> = (0..hosts.len() as i32).collect();
    indices.sort_by(|a, b| {
        hosts[*a as usize]
            .cmp(&hosts[*b as usize])
            .then(ports[*a as usize].cmp(&ports[*b as usize]))
    });
    for pair in indices.windows(2) {
        let (a, b) = (pair[0] as usize, pair[1] as usize);
        if hosts[a] == hosts[b] && ports[a] == ports[b] {
            return vec![-1];
        }
    }
    indices
}

/// 1 when a probe body may be read: HTTP 200 only.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_read_status_code(status: i32) -> i32 {
    i32::from(status == 200)
}

/// 1 when a health-body chunk would pass the 16 KiB cap.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_chunk_code(current: f64, chunk: f64) -> i32 {
    i32::from(current + chunk > 16384.0)
}

/// 1 when a decoded body is a dashboard `/api/status`.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_dashboard_body_code(
    parse_ok: bool,
    is_map: bool,
    version_is_string: bool,
    has_auth: bool,
    has_gateway: bool,
) -> i32 {
    i32::from(parse_ok && is_map && version_is_string && (has_auth || has_gateway))
}

/// 1 when a decoded body is the API server `/health` identity.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_hermes_body_code(
    parse_ok: bool,
    is_map: bool,
    status_ok: bool,
    platform_ok: bool,
) -> i32 {
    i32::from(parse_ok && is_map && status_ok && platform_ok)
}

/// Dashboard label plan: ["1", label] with a version, ["0"] without.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_version_label(
    parse_ok: bool,
    is_map: bool,
    version_is_string: bool,
    version: String,
    host: String,
) -> Vec<String> {
    if parse_ok && is_map && version_is_string && !version.is_empty() {
        vec!["1".to_string(), format!("Hermes {version} ({host})")]
    } else {
        vec!["0".to_string(), format!("Hermes ({host})")]
    }
}

/// Server label plan: ["1", label] with a name, ["0", fallback] without,
/// ["-1"] declines edge non-ASCII so Dart Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_name_label(
    parse_ok: bool,
    is_map: bool,
    name_is_string: bool,
    name: String,
    host: String,
) -> Vec<String> {
    if edge_non_ascii(&name) {
        return vec!["-1".to_string()];
    }
    if parse_ok && is_map && name_is_string && !trim_ascii(&name).is_empty() {
        vec!["1".to_string(), format!("{name} ({host})")]
    } else {
        vec!["0".to_string(), format!("Hermes ({host})")]
    }
}

/// Scheme for a found server.
#[flutter_rust_bridge::frb(sync)]
pub fn lan_scheme(use_https: bool) -> String {
    if use_https { "https" } else { "http" }.to_string()
}

/// Local-terminal support: override -1 follows the platform flags.
#[flutter_rust_bridge::frb(sync)]
pub fn term_supported_code(
    override_code: i32,
    windows: bool,
    linux: bool,
    macos: bool,
) -> i32 {
    if override_code >= 0 {
        i32::from(override_code == 1)
    } else {
        i32::from(windows || linux || macos)
    }
}

/// Helper environment as flattened [key, value, ...], Dart order kept.
#[flutter_rust_bridge::frb(sync)]
pub fn term_env_plan(
    home: String,
    windows: bool,
    has_system_root: bool,
    system_root: String,
) -> Vec<String> {
    let mut out = vec![
        "TERM".to_string(),
        "xterm-256color".to_string(),
        "LANG".to_string(),
        "en_US.UTF-8".to_string(),
        "HOME".to_string(),
        home,
    ];
    if !windows {
        out.push("PATH".to_string());
        out.push("/usr/bin:/bin:/usr/sbin:/sbin".to_string());
        return out;
    }
    if has_system_root && !system_root.is_empty() {
        let root = system_root.trim_end_matches(['\\', '/']);
        out.push("SystemRoot".to_string());
        out.push(root.to_string());
        out.push("PATH".to_string());
        out.push(format!("{root}\\System32;{root}"));
    }
    out
}

/// Packaged PTY helper relative name per platform.
#[flutter_rust_bridge::frb(sync)]
pub fn term_helper_name(windows: bool, macos: bool) -> String {
    if windows {
        "ares-pty.exe"
    } else if macos {
        "../Helpers/ares-pty"
    } else {
        "ares-pty"
    }
    .to_string()
}

/// Write chunk plan as flattened [offset, length, ...] at 64 KiB.
/// [-1] declines a length that cannot cross as i32 indices.
#[flutter_rust_bridge::frb(sync)]
pub fn term_write_chunks(byte_len: f64) -> Vec<i32> {
    if !byte_len.is_finite() || byte_len < 0.0 || byte_len > i32::MAX as f64 {
        return vec![-1];
    }
    let total = byte_len as i64;
    let mut out: Vec<i32> = Vec::new();
    let mut at: i64 = 0;
    while at < total {
        let n = (total - at).min(65536);
        out.push(at as i32);
        out.push(n as i32);
        at += n;
    }
    out
}

/// Resize plan: columns clamped 2..=2000, rows 2..=1000.
#[flutter_rust_bridge::frb(sync)]
pub fn term_resize_plan(columns: i32, rows: i32) -> Vec<i32> {
    vec![columns.clamp(2, 2000), rows.clamp(2, 1000)]
}

fn host_shape(host: &str) -> bool {
    let bytes = host.as_bytes();
    !bytes.is_empty()
        && bytes.len() <= 253
        && bytes[0].is_ascii_alphanumeric()
        && bytes
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || *b == b'.' || *b == b'-')
}

fn user_shape(user: &str) -> bool {
    let bytes = user.as_bytes();
    (1..=64).contains(&bytes.len())
        && bytes
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'-'))
}

fn fingerprint_shape(fingerprint: &str) -> bool {
    let Some(rest) = fingerprint.strip_prefix("SHA256:") else {
        return false;
    };
    rest.len() == 43
        && rest
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/')
}

/// 1 when an SSH destination shape is valid. The password itself never
/// crosses; Dart checks its presence separately.
#[flutter_rust_bridge::frb(sync)]
pub fn term_ssh_destination_code(
    host: String,
    host_is_ipv6: bool,
    user: String,
    port: i32,
    fingerprint: String,
) -> i32 {
    i32::from(
        (host_shape(&host) || host_is_ipv6)
            && user_shape(&user)
            && (1..=65535).contains(&port)
            && fingerprint_shape(&fingerprint),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lan_decisions() {
        assert_eq!(lan_limits_code(8642, 64, 1016, 1.0, 1.0, vec![9119], vec![22]), 1);
        assert_eq!(lan_limits_code(0, 64, 1016, 1.0, 1.0, vec![], vec![]), 0);
        assert_eq!(lan_dashboard_ports(9119, vec![9119, 8642, 8642]), vec![8642]);
        assert_eq!(lan_dashboard_timeout(true), 30);
        let hosts = lan_candidate_hosts(
            3,
            vec![
                "4|0|0|192,168,1,5|".to_string(),
                "4|0|0|8,8,8,8|".to_string(),
                "6|0|0|0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1|::1".to_string(),
            ],
        );
        assert_eq!(hosts, vec!["192.168.1.1", "192.168.1.2", "192.168.1.3"]);
        assert_eq!(
            lan_candidate_targets(
                vec!["Host".to_string()],
                vec![9119],
                9119,
                vec![8642, 9119],
                vec!["host".to_string()],
            ),
            vec!["Host|9119", "host|8642"]
        );
        // integrate53 pins: decline precedence, casing, port-major order.
        let t = |e: Vec<&str>, ep: Vec<i32>, p: i32, xp: Vec<i32>, h: Vec<&str>| {
            lan_candidate_targets(
                e.into_iter().map(str::to_string).collect(),
                ep,
                p,
                xp,
                h.into_iter().map(str::to_string).collect(),
            )
        };
        assert_eq!(t(vec!["a"], vec![], 1, vec![], vec![]), vec!["-1"]); // mismatch
        assert_eq!(t(vec![], vec![], 1, vec![], vec!["a", "Ä"]), vec!["-1"]); // non-ASCII last
        assert_eq!(t(vec!["Ä", "Ä"], vec![1, 1], 1, vec![], vec![]), vec!["-1"]); // decline beats dedup
        assert_eq!(t(vec![], vec![], 1, vec![], vec![]), Vec::<String>::new()); // empty sweep
        assert_eq!(
            t(vec!["HOST"], vec![9], 9, vec![], vec!["host"]),
            vec!["HOST|9"]
        ); // first-wins casing extra
        assert_eq!(
            t(vec![], vec![], 9, vec![], vec!["host", "HOST"]),
            vec!["host|9"]
        ); // first-wins casing sweep
        assert_eq!(
            t(vec![], vec![], 1, vec![2], vec!["a", "b"]),
            vec!["a|1", "b|1", "a|2", "b|2"]
        ); // port-major
        assert_eq!(
            t(vec!["a1", "a"], vec![23, 123], 1, vec![], vec![]),
            vec!["a1|23", "a|123"]
        ); // key boundary
        assert_eq!(
            t(vec!["a|b", "", "::1"], vec![1, 1, 1], 2, vec![], vec![]),
            vec!["a|b|1", "|1", "::1|1"]
        ); // pipe/empty/ipv6 hosts
        assert_eq!(
            t(vec!["a", "a", "a"], vec![0, -1, i32::MAX], 0, vec![], vec![]),
            vec!["a|0", "a|-1", "a|2147483647"]
        ); // port extremes, sweep dup dropped
        assert_eq!(
            t(vec!["[", "{"], vec![1, 1], 1, vec![], vec![]),
            vec!["[|1", "{|1"]
        ); // '[' vs '{' not case pair
        // Large path (>128 candidates, HashSet): casing dedup + hash.
        let mut big: Vec<String> = (0..41).map(|i| format!("h{i}")).collect();
        big.push("HOST".into());
        big.push("host".into());
        let out = lan_candidate_targets(vec![], vec![], 1, vec![2, 3], big);
        assert_eq!(out.len(), 42 * 3);
        assert!(out.contains(&"HOST|1".to_string()));
        assert!(!out.contains(&"host|1".to_string()));
        assert_eq!(
            lan_sort_indices(vec!["b".into(), "a".into()], vec![1, 2]),
            vec![1, 0]
        );
        assert_eq!(lan_chunk_code(16384.0, 1.0), 1);
        assert_eq!(lan_dashboard_body_code(true, true, true, false, true), 1);
        assert_eq!(lan_name_label(true, true, true, "  ".into(), "h".into())[0], "0");
    }

    #[test]
    fn terminal_decisions() {
        assert_eq!(term_supported_code(-1, false, true, false), 1);
        assert_eq!(term_supported_code(0, true, true, true), 0);
        let env = term_env_plan("/home/x".into(), true, true, "C:\\Windows\\\\".into());
        assert_eq!(env[env.len() - 1], "C:\\Windows\\System32;C:\\Windows");
        assert_eq!(term_helper_name(false, true), "../Helpers/ares-pty");
        assert_eq!(term_write_chunks(65537.0), vec![0, 65536, 65536, 1]);
        assert_eq!(term_resize_plan(1, 5000), vec![2, 1000]);
        let fp = format!("SHA256:{}", "A".repeat(43));
        assert_eq!(
            term_ssh_destination_code("host-1.example".into(), false, "user_1".into(), 22, fp),
            1
        );
        assert_eq!(
            term_ssh_destination_code("-bad".into(), false, "user".into(), 22, "x".into()),
            0
        );
    }
}
