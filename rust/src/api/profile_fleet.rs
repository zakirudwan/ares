//! Server-profile switcher and fleet SSH decisions, flag/code/count only.
//! Dart keeps HTTP, JSON maps, objects, files, processes, crypto, all
//! text (profile names, connection ids, host/user, key material, paths)
//! and originals as fallback. Trim/lowercase/regex/split/format stay in
//! Dart; only flags and counts cross. Impossible flag combinations
//! decline -1 so the Dart original decides.

// ---- Server profile switcher ----

/// normalizeServerProfile: 1 keep Dart-trimmed profile, 0 null,
/// -1 decline impossible flags (trimmed-empty without a profile;
/// trimmed_empty is guarded false when profile is null).
#[flutter_rust_bridge::frb(sync)]
pub fn sp_normalize_code(has_profile: bool, trimmed_empty: bool) -> i32 {
    if !has_profile && trimmed_empty {
        return -1;
    }
    i32::from(has_profile && !trimmed_empty)
}

/// isValidServerProfileName: 1 valid, 0 invalid, -1 decline impossible
/// flags. Dart computes empty/trim/slash/bad-char (Unicode exact).
#[flutter_rust_bridge::frb(sync)]
pub fn sp_valid_code(
    is_empty: bool,
    trim_differs: bool,
    has_separator: bool,
    has_ws_or_control: bool,
) -> i32 {
    // Flags are guarded in Dart short-circuit order; a later flag true
    // behind a closed guard is impossible.
    if (trim_differs && is_empty)
        || (has_separator && (is_empty || trim_differs))
        || (has_ws_or_control && (is_empty || trim_differs || has_separator))
    {
        return -1;
    }
    i32::from(!is_empty && !trim_differs && !has_separator && !has_ws_or_control)
}

/// supportsServerProfileSwitching.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_supports_code(single_login: bool, is_local_device: bool) -> i32 {
    i32::from(single_login && !is_local_device)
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

/// ServerProfileLoadException text choice: 0 detail, 1 HTTP, 2 plain.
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

/// SshDestination validation: 1 ok, 0 invalid, -1 decline impossible
/// flags. Dart computes DNS/user regex, trim, percent; `is_ipv6` is
/// guarded behind !dns_ok exactly like the Dart short-circuit.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_destination_code(
    dns_ok: bool,
    is_ipv6: bool,
    host_trim_differs: bool,
    host_has_percent: bool,
    user_ok: bool,
    port: i32,
) -> i32 {
    if (dns_ok && (is_ipv6 || host_trim_differs || host_has_percent)) {
        return -1;
    }
    let bad = (!dns_ok && !is_ipv6)
        || host_trim_differs
        || host_has_percent
        || !user_ok
        || !(1..=65535).contains(&port);
    i32::from(!bad)
}


/// SshPublicKey.parse shape: 1 keep Dart parts[1], 0 publicKeyRequired,
/// -1 decline impossible flags. Dart trims/splits/regex (Unicode exact);
/// first/second flags are guarded behind part count.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_pubkey_shape_code(
    parts_len: i32,
    first_is_ed25519: bool,
    second_shape_ok: bool,
) -> i32 {
    if parts_len < 0
        || (first_is_ed25519 && parts_len < 1)
        || (second_shape_ok && parts_len < 2)
    {
        return -1;
    }
    i32::from(parts_len >= 2 && first_is_ed25519 && second_shape_ok)
}

/// Decoded key bytes check: 51 bytes with the ssh-ed25519 prefix.
/// Dart keeps the bytes; prefix flag guarded behind length 51.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_pubkey_bytes_code(bytes_len: i32, prefix_equal: bool) -> i32 {
    if bytes_len < 0 || (prefix_equal && bytes_len != 51) {
        return -1;
    }
    i32::from(bytes_len == 51 && prefix_equal)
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


/// Identity path shape: 1 ok, 0 absoluteIdentityRequired. Dart keeps
/// the path; `has_control_or_percent` is its regex scan, guarded
/// behind is_absolute. DEL 0x7f is allowed here, unlike profile names.
#[flutter_rust_bridge::frb(sync)]
pub fn fs_identity_code(is_absolute: bool, has_control_or_percent: bool) -> i32 {
    if has_control_or_percent && !is_absolute {
        return -1;
    }
    i32::from(is_absolute && !has_control_or_percent)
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


#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_decisions() {
        assert_eq!(sp_normalize_code(false, false), 0);
        assert_eq!(sp_normalize_code(true, false), 1);
        assert_eq!(sp_normalize_code(true, true), 0);
        assert_eq!(sp_normalize_code(false, true), -1);
        assert_eq!(sp_valid_code(false, false, false, false), 1);
        assert_eq!(sp_valid_code(false, false, true, false), 0);
        assert_eq!(sp_valid_code(false, true, false, false), 0);
        assert_eq!(sp_valid_code(true, false, false, false), 0);
        assert_eq!(sp_valid_code(true, true, false, false), -1);
        assert_eq!(sp_valid_code(false, true, true, false), -1);
        assert_eq!(sp_valid_code(false, false, true, true), -1);
        assert_eq!(sp_supports_code(true, false), 1);
        assert_eq!(sp_supports_code(true, true), 0);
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
        assert_eq!(fs_destination_code(true, false, false, false, true, 22), 1);
        assert_eq!(fs_destination_code(false, false, false, false, true, 22), 0);
        assert_eq!(fs_destination_code(false, true, false, false, true, 22), 1);
        assert_eq!(fs_destination_code(true, false, false, false, true, 0), 0);
        assert_eq!(fs_destination_code(true, true, false, false, true, 22), -1);
        assert_eq!(fs_destination_code(true, false, true, false, true, 22), -1);
        assert_eq!(fs_pubkey_shape_code(3, true, true), 1);
        assert_eq!(fs_pubkey_shape_code(2, false, false), 0);
        assert_eq!(fs_pubkey_shape_code(1, true, true), -1);
        assert_eq!(fs_pubkey_shape_code(0, true, false), -1);
        assert_eq!(fs_pubkey_shape_code(-1, false, false), -1);
        assert_eq!(fs_pubkey_bytes_code(51, true), 1);
        assert_eq!(fs_pubkey_bytes_code(51, false), 0);
        assert_eq!(fs_pubkey_bytes_code(50, true), -1);
        assert_eq!(fs_enrolled_code(true, false), 0);
        assert_eq!(fs_enroll_result_code(false, true), 0);
        assert_eq!(fs_enroll_result_code(true, false), 1);
        assert_eq!(fs_enroll_result_code(false, false), 2);
        assert_eq!(fs_supported_code(false, true, false), 1);
        assert_eq!(fs_identity_code(true, false), 1);
        assert_eq!(fs_identity_code(true, true), 0);
        assert_eq!(fs_identity_code(false, false), 0);
        assert_eq!(fs_identity_code(false, true), -1);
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
    }
}
