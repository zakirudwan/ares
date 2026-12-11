//! Server-profile switcher and fleet SSH decisions.
//! Dart keeps HTTP, JSON maps, objects, files, processes, crypto and
//! originals as fallback. Header/head decisions are flag-only: response
//! text, header names/values and body never cross. Other String inputs
//! (profile names, host/user shape, a public key's public encoding) still
//! cross in older functions below.
//! String inputs Dart trims/lowercases decline non-ASCII so Unicode
//! semantics stay exact in the Dart fallback.

fn dart_trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' '))
}

fn encode_component(s: &str) -> String {
    // Uri.encodeComponent on ASCII: unreserved A-Za-z0-9-_.!~*'() stay.
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'!' | b'~'
            | b'*' | b'\'' | b'(' | b')' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

// ---- Server profile switcher ----

/// normalizeServerProfile / optionalString: ["1", trimmed], ["0"] null,
/// ["-1"] decline non-ASCII (Unicode trim stays Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn sp_normalize_plan(profile: Option<String>) -> Vec<String> {
    let Some(p) = profile else {
        return vec!["0".into()];
    };
    if !p.is_ascii() {
        return vec!["-1".into()];
    }
    let t = dart_trim_ascii(&p);
    if t.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), t.to_string()]
    }
}

/// isValidServerProfileName: 1 valid, 0 invalid, -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_valid_code(name: String) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    if name.is_empty() || dart_trim_ascii(&name) != name {
        return 0;
    }
    if name.contains('/') || name.contains('\\') {
        return 0;
    }
    if name
        .bytes()
        .any(|b| b.is_ascii_whitespace() || b < 0x20 || b == 0x7f)
    {
        return 0;
    }
    1
}

/// supportsServerProfileSwitching.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_supports_code(single_login: bool, is_local_device: bool) -> i32 {
    i32::from(single_login && !is_local_device)
}

/// connectionProfileScopeKey: ["1", key], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_scope_key_plan(connection_id: String, profile: Option<String>) -> Vec<String> {
    if !connection_id.is_ascii() {
        return vec!["-1".into()];
    }
    let plan = sp_normalize_plan(profile);
    match plan[0].as_str() {
        "-1" => vec!["-1".into()],
        "0" => vec!["1".into(), connection_id],
        _ => vec![
            "1".into(),
            format!("{connection_id}::profile:{}", encode_component(&plan[1])),
        ],
    }
}

/// connectionProfileScopePrefix.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_scope_prefix(connection_id: String) -> String {
    format!("{connection_id}::profile:")
}

/// ServerProfileOption.title: ["1", title], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_title_plan(display_name: Option<String>, name: String) -> Vec<String> {
    if !name.is_ascii() || display_name.as_deref().is_some_and(|d| !d.is_ascii()) {
        return vec!["-1".into()];
    }
    match display_name {
        Some(d) if !d.is_empty() && d != name => vec!["1".into(), format!("{d} ({name})")],
        _ => vec!["1".into(), name],
    }
}

/// fetchServerProfiles status: 0 unsupported, 1 auth, 2 network, 3 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_status_code(status: i32) -> i32 {
    match status {
        404 | 405 | 501 => 0,
        401 | 403 => 1,
        200..=299 => 3,
        _ => 2,
    }
}

/// Best-effort /profiles/active gate: 1 may parse current, 0 skip.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_active_gate_code(status: i32) -> i32 {
    i32::from((200..300).contains(&status))
}

/// ServerProfileLoadException.toString choice: 0 detail, 1 HTTP, 2 plain.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_error_text_code(has_detail: bool, has_status: bool) -> i32 {
    if has_detail {
        0
    } else if has_status {
        1
    } else {
        2
    }
}

// ---- Fleet SSH ----

fn dns_ok(host: &str) -> bool {
    // ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$
    let b = host.as_bytes();
    !b.is_empty()
        && b.len() <= 253
        && b[0].is_ascii_alphanumeric()
        && b[1..]
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || *c == b'.' || *c == b'-')
}

fn user_ok(user: &str) -> bool {
    // ^[a-zA-Z0-9_][a-zA-Z0-9._-]{0,63}$
    let b = user.as_bytes();
    !b.is_empty()
        && b.len() <= 64
        && (b[0].is_ascii_alphanumeric() || b[0] == b'_')
        && b[1..]
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'_' | b'-'))
}

/// SshDestination validation: 1 ok, 0 invalid, -1 decline non-ASCII.
/// `is_ipv6` is Dart's InternetAddress.tryParse type check.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_destination_code(host: String, user: String, port: i32, is_ipv6: bool) -> i32 {
    if !host.is_ascii() || !user.is_ascii() {
        return -1;
    }
    let bad = (!dns_ok(&host) && !is_ipv6)
        || dart_trim_ascii(&host) != host
        || host.contains('%')
        || !user_ok(&user)
        || !(1..=65535).contains(&port);
    i32::from(!bad)
}

/// SshDestination.label.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_label(user: String, host: String, port: i32) -> String {
    format!("{user}@{host}:{port}")
}

/// pinKey hash input: lowercased host:port. ["1", input], ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_pin_input_plan(host: String, port: i32) -> Vec<String> {
    if !host.is_ascii() {
        return vec!["-1".into()];
    }
    vec!["1".into(), format!("{}:{port}", host.to_ascii_lowercase())]
}

/// SshPublicKey.parse shape: ["1", encoded], ["0"] publicKeyRequired,
/// ["-1"] decline non-ASCII (Dart \s split stays exact).
#[flutter_rust_bridge::frb(sync)]
pub fn fs_pubkey_shape_plan(input: String) -> Vec<String> {
    if !input.is_ascii() {
        return vec!["-1".into()];
    }
    let parts: Vec<&str> = dart_trim_ascii(&input)
        .split(|c: char| matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' '))
        .filter(|p| !p.is_empty())
        .collect();
    if parts.len() < 2
        || parts[0] != "ssh-ed25519"
        || parts[1].len() != 68
        || !parts[1]
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/')
    {
        return vec!["0".into()];
    }
    vec!["1".into(), parts[1].to_string()]
}

/// Decoded key bytes check: 51 bytes with the ssh-ed25519 prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_pubkey_bytes_code(bytes: Vec<u8>) -> i32 {
    let prefix: [u8; 19] = [
        0, 0, 0, 11, b's', b's', b'h', b'-', b'e', b'd', b'2', b'5', b'5', b'1', b'9', 0, 0, 0,
        32,
    ];
    i32::from(bytes.len() == 51 && bytes[..19] == prefix)
}

/// Fingerprint padding strip (base64 '=' removal).
#[flutter_rust_bridge::frb(sync)]
pub fn fs_strip_equals(s: String) -> String {
    s.replace('=', "")
}

/// SshPublicKey.line.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_key_line(encoded: String) -> String {
    format!("ares-pinned ssh-ed25519 {encoded}\n")
}

/// enrolled() shape: 0 unenrolled (empty), 1 parse rest, 2 invalidSavedKey
/// prefix. Equality with key.line is checked by fs_enrolled_equal_code.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_enrolled_code(empty: bool, has_prefix: bool) -> i32 {
    if empty {
        0
    } else if has_prefix {
        1
    } else {
        2
    }
}

/// enrolled() final equality: 1 return key, 0 invalidSavedKey.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_enrolled_equal_code(equal: bool) -> i32 {
    i32::from(equal)
}

/// enroll() outcome: 0 return, 1 enrollmentUnverified, 2 differentKeyPinned.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_enroll_result_code(existing_null: bool, encoded_equal: bool) -> i32 {
    if !existing_null && encoded_equal {
        0
    } else if existing_null {
        1
    } else {
        2
    }
}

/// FleetSsh.supported.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_supported_code(is_macos: bool, is_linux: bool, is_windows: bool) -> i32 {
    i32::from(is_macos || is_linux || is_windows)
}

/// _binary path. SystemRoot presence/value stays Dart-side for Windows:
/// ["1", path] non-Windows or with root, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_binary_plan(is_windows: bool, system_root: Option<String>) -> Vec<String> {
    if !is_windows {
        return vec!["1".into(), "/usr/bin/ssh".into()];
    }
    match system_root {
        Some(r) => vec!["1".into(), format!("{r}\\System32\\OpenSSH\\ssh.exe")],
        // Dart interpolates null as "null".
        None => vec!["1".into(), "null\\System32\\OpenSSH\\ssh.exe".into()],
    }
}

/// Identity path shape: 1 ok, 0 absoluteIdentityRequired. `is_absolute`
/// is Dart File.isAbsolute; control/% scan is exact on any string.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_identity_code(is_absolute: bool, identity: String) -> i32 {
    let bad = !is_absolute
        || identity
            .chars()
            .any(|c| (c as u32) <= 0x1f || c == '%');
    i32::from(!bad)
}

/// _start gates in Dart order: 0 openSshUnavailable, 1 confirmHostKey,
/// 2 absoluteIdentityRequired, 3 proceed. Identity code only consulted
/// when an identity is present, exactly like Dart short-circuit.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_start_gate_code(
    supported: bool,
    binary_exists: bool,
    enrolled_null: bool,
    has_identity: bool,
    identity_ok: bool,
) -> i32 {
    if !supported || !binary_exists {
        0
    } else if enrolled_null {
        1
    } else if has_identity && !identity_ok {
        2
    } else {
        3
    }
}

/// Environment: 1 include SSH_AUTH_SOCK (no identity), 0 omit.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_env_auth_code(has_identity: bool) -> i32 {
    i32::from(!has_identity)
}

/// Remote loopback port: 1 ok, 0 invalidRemotePort.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_port_code(port: i32) -> i32 {
    i32::from((1..=65535).contains(&port))
}

/// readLoopback chunk cap: 1 previewTooLarge, 0 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_chunk_code(current_len: i32, chunk_len: i32) -> i32 {
    i32::from(current_len as i64 + chunk_len as i64 > 65536)
}

/// HTTP head check flag-only: Dart computes head-end index (count) and
/// status-line regex; head/body text never crosses. Returns head-end
/// index, -1 httpNotOk, -2 decline impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_http_head_plan(head_end: i32, status_ok: bool) -> i32 {
    if head_end < -1 || (status_ok && !(12..=8192).contains(&head_end)) {
        return -2;
    }
    if !(0..=8192).contains(&head_end) || !status_ok {
        -1
    } else {
        head_end
    }
}

/// Lowercased header lines flag-only: per-line prefix flags computed in
/// Dart; header names/values never cross. 1 encodedResponse, 0 ok,
/// -1 decline ragged flag vectors.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_headers_encoded_code(transfer: Vec<bool>, content: Vec<bool>) -> i32 {
    if transfer.len() != content.len()
        || transfer.is_empty()
        || transfer[0]
        || content[0]
    {
        return -1;
    }
    i32::from(transfer.iter().chain(content.iter()).any(|f| *f))
}

/// Preview content-type flag-only: per-line regex flags computed in Dart;
/// header text never crosses. 1 supported, 0 previewTypeUnsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_content_type_code(supported: Vec<bool>) -> i32 {
    if supported.is_empty() || supported[0] {
        return -1;
    }
    i32::from(supported.iter().any(|f| *f))
}

/// Health body: 1 ok, 0 healthUnconfirmed.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_health_code(is_map: bool, ok_true: bool) -> i32 {
    i32::from(is_map && ok_true)
}

/// readLoopback request path: preview "/" else "/api/health".
#[flutter_rust_bridge::frb(sync)]
pub fn fs_request_path(preview: bool) -> String {
    if preview {
        "/".into()
    } else {
        "/api/health".into()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_decisions() {
        assert_eq!(sp_normalize_plan(None), ["0"]);
        assert_eq!(sp_normalize_plan(Some("  a ".into())), ["1", "a"]);
        assert_eq!(sp_normalize_plan(Some(" ".into())), ["0"]);
        assert_eq!(sp_normalize_plan(Some("é".into())), ["-1"]);
        assert_eq!(sp_valid_code("work-1".into()), 1);
        assert_eq!(sp_valid_code("a/b".into()), 0);
        assert_eq!(sp_valid_code(" a".into()), 0);
        assert_eq!(sp_valid_code("".into()), 0);
        assert_eq!(sp_supports_code(true, false), 1);
        assert_eq!(sp_supports_code(true, true), 0);
        assert_eq!(
            sp_scope_key_plan("c1".into(), Some("a b".into())),
            ["1", "c1::profile:a%20b"]
        );
        assert_eq!(sp_scope_key_plan("c1".into(), None), ["1", "c1"]);
        assert_eq!(sp_scope_prefix("c1".into()), "c1::profile:");
        assert_eq!(
            sp_title_plan(Some("Work".into()), "work".into()),
            ["1", "Work (work)"]
        );
        assert_eq!(sp_title_plan(None, "work".into()), ["1", "work"]);
        assert_eq!(sp_status_code(404), 0);
        assert_eq!(sp_status_code(403), 1);
        assert_eq!(sp_status_code(500), 2);
        assert_eq!(sp_status_code(200), 3);
        assert_eq!(sp_active_gate_code(204), 1);
        assert_eq!(sp_error_text_code(true, true), 0);
        assert_eq!(sp_error_text_code(false, true), 1);
        assert_eq!(sp_error_text_code(false, false), 2);
    }

    #[test]
    fn fleet_decisions() {
        assert_eq!(
            fs_destination_code("host.example".into(), "user_1".into(), 22, false),
            1
        );
        assert_eq!(
            fs_destination_code("-bad".into(), "user".into(), 22, false),
            0
        );
        assert_eq!(
            fs_destination_code("::1".into(), "user".into(), 22, true),
            1
        );
        assert_eq!(
            fs_destination_code("host".into(), "user".into(), 0, false),
            0
        );
        assert_eq!(fs_label("u".into(), "h".into(), 22), "u@h:22");
        assert_eq!(fs_pin_input_plan("HOST".into(), 22), ["1", "host:22"]);
        let enc = "A".repeat(68);
        assert_eq!(
            fs_pubkey_shape_plan(format!("ssh-ed25519 {enc} comment")),
            ["1", enc.as_str()]
        );
        assert_eq!(fs_pubkey_shape_plan("ssh-rsa x".into()), ["0"]);
        let mut bytes = vec![
            0, 0, 0, 11, b's', b's', b'h', b'-', b'e', b'd', b'2', b'5', b'5', b'1', b'9', 0,
            0, 0, 32,
        ];
        bytes.extend([7u8; 32]);
        assert_eq!(fs_pubkey_bytes_code(bytes), 1);
        assert_eq!(fs_strip_equals("ab==".into()), "ab");
        assert_eq!(fs_enrolled_code(true, false), 0);
        assert_eq!(fs_enroll_result_code(false, true), 0);
        assert_eq!(fs_enroll_result_code(true, false), 1);
        assert_eq!(fs_enroll_result_code(false, false), 2);
        assert_eq!(fs_supported_code(false, true, false), 1);
        assert_eq!(fs_binary_plan(false, None), ["1", "/usr/bin/ssh"]);
        assert_eq!(fs_identity_code(true, "/home/u/key".into()), 1);
        assert_eq!(fs_identity_code(true, "/home/u/%h".into()), 0);
        assert_eq!(fs_start_gate_code(true, true, false, false, false), 3);
        assert_eq!(fs_start_gate_code(false, true, false, false, false), 0);
        assert_eq!(fs_port_code(65535), 1);
        assert_eq!(fs_chunk_code(65536, 1), 1);
        assert_eq!(fs_http_head_plan(15, true), 15);
        assert_eq!(fs_http_head_plan(12, true), 12);
        assert_eq!(fs_http_head_plan(8192, true), 8192);
        assert_eq!(fs_http_head_plan(8193, true), -2);
        assert_eq!(fs_http_head_plan(8193, false), -1);
        assert_eq!(fs_http_head_plan(-1, true), -2);
        assert_eq!(fs_http_head_plan(-1, false), -1);
        assert_eq!(fs_http_head_plan(5, true), -2);
        assert_eq!(fs_http_head_plan(-2, false), -2);
        assert_eq!(fs_http_head_plan(12, false), -1);
        assert_eq!(fs_headers_encoded_code(vec![false, false], vec![false, true]), 1);
        assert_eq!(fs_headers_encoded_code(vec![false, false], vec![false, false]), 0);
        assert_eq!(fs_headers_encoded_code(vec![], vec![]), -1);
        assert_eq!(fs_headers_encoded_code(vec![true], vec![false]), -1);
        assert_eq!(fs_headers_encoded_code(vec![true], vec![]), -1);
        assert_eq!(fs_content_type_code(vec![false, true]), 1);
        assert_eq!(fs_content_type_code(vec![false]), 0);
        assert_eq!(fs_content_type_code(vec![]), -1);
        assert_eq!(fs_content_type_code(vec![true]), -1);
        assert_eq!(fs_health_code(true, true), 1);
        assert_eq!(fs_request_path(true), "/");
    }
}
