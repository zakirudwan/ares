//! Client-certificate service + model admin decisions. Dart keeps files,
//! parsers, SecurityContext, objects, secrets and originals as fallback.
//! Certificate/key/password material never crosses; only flags/lengths/codes.

fn b(v: bool) -> i32 {
    i32::from(v)
}

/// Lease run gate: 1 throw closed.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_run_throw_code(closed: bool) -> i32 {
    b(closed)
}

/// whenClosed already complete: 1 immediate value.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_when_closed_code(closed: bool, operations: i32) -> i32 {
    b(closed && operations == 0)
}

/// Close: 1 immediate value, 0 join admitted work.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_close_code(operations: i32) -> i32 {
    b(operations == 0)
}

/// Retain gate: 1 throw (closed with no admitted work).
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_retain_throw_code(closed: bool, operations: i32) -> i32 {
    b(closed && operations == 0)
}

/// Retain identity gate: 1 throw closed.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_retain_identity_throw_code(closed: bool) -> i32 {
    b(closed)
}

/// Reference count after release: -1 remove entry, else remaining count.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_release_plan(remaining: i32) -> i32 {
    if remaining == 0 { -1 } else { remaining }
}

/// Release-if-closed gate: 1 release all paths.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_lease_release_all_code(closed: bool, operations: i32) -> i32 {
    b(closed && operations == 0)
}

/// Password presence: 1 usable (non-null, non-empty), 0 treat as null.
/// Only the presence flag crosses, never the password.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_password_present_code(present: bool) -> i32 {
    b(present)
}

/// PKCS12 MAC mismatch: 1 password needed, 0 password-or-corrupt.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_mac_mismatch_code(password_present: bool) -> i32 {
    b(!password_present)
}

/// Identity route: 0 cert+key pair, 1 cert+staged key, 2 key+staged cert,
/// 3 lone half (return null), 4 not a certificate file (throw).
#[flutter_rust_bridge::frb(sync)]
pub fn cert_identity_route_code(
    has_cert: bool,
    has_key: bool,
    has_staged_key: bool,
    has_staged_cert: bool,
) -> i32 {
    if has_cert && has_key {
        0
    } else if has_cert && has_staged_key {
        1
    } else if has_key && has_staged_cert {
        2
    } else if has_cert || has_key {
        3
    } else {
        4
    }
}

/// PKCS12 sniff: DER SEQUENCE 0x30 0x82 with length over 2.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_looks_pkcs12_code(len: i32, first: i32, second: i32) -> i32 {
    b(len > 2 && first == 0x30 && second == 0x82)
}

/// PEM header block valid: every line Name colon value, Dart regex
/// anchored, optional trailing newline per line. Empty is invalid.
/// Returns -1 decline non-ASCII so Dart stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_pem_header_code(header: String) -> i32 {
    if !header.is_ascii() {
        return -1;
    }
    if header.is_empty() {
        return 0;
    }
    let mut rest = header.as_str();
    while !rest.is_empty() {
        let (line, next) = match rest.find('\n') {
            Some(i) => (&rest[..i], &rest[i + 1..]),
            None => (rest, ""),
        };
        let Some(colon) = line.find(':') else {
            return 0;
        };
        let name = &line[..colon];
        if name.is_empty()
            || !name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'-')
        {
            return 0;
        }
        rest = next;
    }
    1
}

/// Earliest PEM block index plan: index into indices of the smallest
/// non-negative value, ties keep the first label; -1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_earliest_block_plan(indices: Vec<i32>) -> i32 {
    let mut best: i32 = -1;
    let mut best_value: i32 = -1;
    for (i, value) in indices.iter().enumerate() {
        if *value >= 0 && (best_value < 0 || *value < best_value) {
            best_value = *value;
            best = i as i32;
        }
    }
    best
}

/// Slice PEM document: 1 keep headers above block, 0 block only.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_slice_headers_code(
    has_boundary: bool,
    header_trim_empty: bool,
    header_valid: bool,
) -> i32 {
    b(has_boundary && !header_trim_empty && header_valid)
}

/// PEM pair reject: 1 not a PEM certificate, 2 not a PEM private key, 0 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_pem_pair_reject_code(
    has_cert_begin: bool,
    has_begin: bool,
    has_private_key_end: bool,
) -> i32 {
    if !has_cert_begin {
        1
    } else if !has_begin || !has_private_key_end {
        2
    } else {
        0
    }
}

/// Encrypted key gate: 1 password needed (throw), 0 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_encrypted_gate_code(encrypted: bool, password_present: bool) -> i32 {
    b(encrypted && !password_present)
}

/// Password to retain: 1 retain supplied password, 0 store null.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_retain_password_code(encrypted: bool) -> i32 {
    b(encrypted)
}

/// Import failure after unloadable pair: 1 password-or-corrupt,
/// 0 pair-unloadable. passwordRelated mirrors encrypted.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_unloadable_code(encrypted: bool) -> i32 {
    b(encrypted)
}

/// Commit: 1 already permanent (return unchanged), 0 move staged.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_commit_code(is_staged: bool) -> i32 {
    b(!is_staged)
}

/// Discard: 1 delete staged directory, 0 leave permanent alone.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_discard_code(is_staged: bool) -> i32 {
    b(is_staged)
}

/// Delete permanent: 1 delete, 0 leave (outside root or staged).
#[flutter_rust_bridge::frb(sync)]
pub fn cert_delete_code(within_root: bool, is_staged: bool) -> i32 {
    b(within_root && !is_staged)
}

/// Cleanup staging entity: 1 delete directory unless leased.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_cleanup_entity_code(is_directory: bool) -> i32 {
    b(is_directory)
}

/// Delete-unreferenced entity: 1 delete, 0 keep.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_unreferenced_code(
    is_directory: bool,
    within_staging: bool,
    referenced: bool,
) -> i32 {
    b(is_directory && !within_staging && !referenced)
}

/// Delete directory gate: 1 delete, 0 skip (leased or missing).
#[flutter_rust_bridge::frb(sync)]
pub fn cert_delete_directory_code(
    unless_leased: bool,
    leased: bool,
    exists: bool,
) -> i32 {
    b(!(unless_leased && leased) && exists)
}

/// Within path: equal, or candidate under parent plus separator.
/// Separator is a single char code; -1 decline non-ASCII paths.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_is_within_code(candidate: String, parent: String, separator: i32) -> i32 {
    if !candidate.is_ascii() || !parent.is_ascii() || !(0..=127).contains(&separator) {
        return -1;
    }
    let sep = separator as u8 as char;
    let cand = normalize_path(&candidate, sep);
    let par = normalize_path(&parent, sep);
    b(cand == par || cand.starts_with(&format!("{par}{sep}")))
}

/// Normalized path: strip trailing separators while length stays over 1.
/// Empty string declines so Dart stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_normalize_path_plan(path: String, separator: i32) -> Option<String> {
    if !path.is_ascii() || !(0..=127).contains(&separator) {
        return None;
    }
    let sep = separator as u8 as char;
    Some(normalize_path(&path, sep).to_string())
}

fn normalize_path(path: &str, sep: char) -> &str {
    let mut value = path;
    while value.len() > 1 && value.ends_with(sep) {
        value = &value[..value.len() - 1];
    }
    value
}

/// Encrypted marker: PKCS8 label or traditional Proc-Type header flag.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_encrypted_marker_code(has_label: bool, has_proc_type: bool) -> i32 {
    b(has_label || has_proc_type)
}

/// Label resolve: 1 use trimmed label, 0 fall back to CN/default.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_label_code(trimmed_empty: bool) -> i32 {
    b(!trimmed_empty)
}

/// CN resolve: 1 use CN, 0 use default label.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_cn_code(cn_present: bool) -> i32 {
    b(cn_present)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cert_decisions() {
        assert_eq!(cert_identity_route_code(true, true, false, false), 0);
        assert_eq!(cert_identity_route_code(true, false, true, false), 1);
        assert_eq!(cert_identity_route_code(false, true, false, true), 2);
        assert_eq!(cert_identity_route_code(true, false, false, false), 3);
        assert_eq!(cert_identity_route_code(false, false, true, true), 4);
        assert_eq!(cert_looks_pkcs12_code(3, 0x30, 0x82), 1);
        assert_eq!(cert_looks_pkcs12_code(2, 0x30, 0x82), 0);
        assert_eq!(cert_pem_header_code("Proc-Type: 4,ENCRYPTED\n".into()), 1);
        assert_eq!(cert_pem_header_code("DEK-Info: AES-256-CBC,AB\n".into()), 1);
        assert_eq!(cert_pem_header_code("no colon\n".into()), 0);
        assert_eq!(cert_pem_header_code("".into()), 0);
        assert_eq!(cert_pem_header_code("X: é\n".into()), -1);
        assert_eq!(cert_earliest_block_plan(vec![-1, 40, 12, 12]), 2);
        assert_eq!(cert_earliest_block_plan(vec![-1, -1]), -1);
        assert_eq!(cert_pem_pair_reject_code(false, true, true), 1);
        assert_eq!(cert_pem_pair_reject_code(true, true, false), 2);
        assert_eq!(cert_pem_pair_reject_code(true, true, true), 0);
        assert_eq!(cert_is_within_code("/a/b/".into(), "/a".into(), 47), 1);
        assert_eq!(cert_is_within_code("/ab".into(), "/a".into(), 47), 0);
        assert_eq!(cert_is_within_code("/a".into(), "/a/".into(), 47), 1);
        assert_eq!(cert_normalize_path_plan("/a//".into(), 47).unwrap(), "/a");
        assert_eq!(cert_normalize_path_plan("/".into(), 47).unwrap(), "/");
        assert!(cert_normalize_path_plan("/é/".into(), 47).is_none());
    }

    #[test]
    fn cert_gates() {
        assert_eq!(cert_lease_when_closed_code(true, 0), 1);
        assert_eq!(cert_lease_retain_throw_code(true, 1), 0);
        assert_eq!(cert_lease_release_plan(0), -1);
        assert_eq!(cert_mac_mismatch_code(false), 1);
        assert_eq!(cert_encrypted_gate_code(true, false), 1);
        assert_eq!(cert_delete_code(true, true), 0);
        assert_eq!(cert_unreferenced_code(true, false, false), 1);
        assert_eq!(cert_delete_directory_code(true, true, true), 0);
    }
}

const EFFORT_LEVELS: [&str; 8] = [
    "none", "minimal", "low", "medium", "high", "xhigh", "max", "ultra",
];

fn effort_index(value: &str) -> i32 {
    EFFORT_LEVELS
        .iter()
        .position(|level| *level == value)
        .map(|i| i as i32)
        .unwrap_or(-1)
}

fn ascii_trim(value: &str) -> &str {
    value.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r'))
}

/// Effort clamp plan: empty vec decline non-ASCII, [0] null,
/// [1, picked index, wire index] clamp.
#[flutter_rust_bridge::frb(sync)]
pub fn model_effort_clamp_plan(effort: String, wire: String) -> Vec<i32> {
    if !effort.is_ascii() || !wire.is_ascii() {
        return Vec::new();
    }
    let picked = ascii_trim(&effort).to_ascii_lowercase();
    let sent = ascii_trim(&wire).to_ascii_lowercase();
    if sent.is_empty() || sent == picked {
        return vec![0];
    }
    let picked_index = effort_index(&picked);
    let sent_index = effort_index(&sent);
    if picked_index < 0 || sent_index < 0 {
        return vec![0];
    }
    vec![1, picked_index, sent_index]
}

/// Preset save: 1 chooseProvider, 2 knownEffort, 0 ok, -1 decline.
/// Effort exact match, no trim or lower.
#[flutter_rust_bridge::frb(sync)]
pub fn model_preset_save_code(
    provider: String,
    model: String,
    effort_present: bool,
    effort: String,
) -> i32 {
    if !provider.is_ascii() || !model.is_ascii() {
        return -1;
    }
    if ascii_trim(&provider).is_empty() || ascii_trim(&model).is_empty() {
        return 1;
    }
    if effort_present && effort_index(&effort) < 0 {
        return 2;
    }
    0
}

/// Preset merge source: 1 new value, 0 previous value.
#[flutter_rust_bridge::frb(sync)]
pub fn model_preset_merge_code(new_present: bool) -> i32 {
    b(new_present)
}

/// Env key shape: first A-Z then A-Z 0-9 underscore, max 128.
#[flutter_rust_bridge::frb(sync)]
pub fn model_env_key_code(key: String) -> i32 {
    let bytes = key.as_bytes();
    b(!bytes.is_empty()
        && bytes.len() <= 128
        && bytes[0].is_ascii_uppercase()
        && bytes[1..]
            .iter()
            .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || *c == b'_'))
}

/// Key var: password flag or suffix API key, token, key.
#[flutter_rust_bridge::frb(sync)]
pub fn model_is_key_var_code(key: String, is_password: bool) -> i32 {
    b(is_password
        || key.ends_with("_API_KEY")
        || key.ends_with("_TOKEN")
        || key.ends_with("_KEY"))
}

/// Provider group row keep: category, name, env key shape flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_provider_row_code(
    is_map: bool,
    category_provider: bool,
    name: String,
    env_key: String,
) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    let trimmed = ascii_trim(&name);
    b(is_map
        && category_provider
        && !trimmed.is_empty()
        && trimmed != "Other"
        && model_env_key_code(env_key) == 1)
}

/// Primary pick plan over flattened flags per entry:
/// provider_primary, advanced, is_key_var. Returns entry index or -1.
/// Empty vec decline ragged.
#[flutter_rust_bridge::frb(sync)]
pub fn model_primary_plan(flags: Vec<bool>) -> Vec<i32> {
    if flags.len() % 3 != 0 {
        return Vec::new();
    }
    let entries = flags.len() / 3;
    for pass in 0..3 {
        for i in 0..entries {
            let primary = flags[i * 3];
            let advanced = flags[i * 3 + 1];
            let key_var = flags[i * 3 + 2];
            let hit = match pass {
                0 => primary && key_var,
                1 => !advanced && key_var,
                _ => key_var,
            };
            if hit {
                return vec![i as i32];
            }
        }
    }
    vec![-1]
}

/// Saved flag: any is_set true.
#[flutter_rust_bridge::frb(sync)]
pub fn model_saved_code(is_set: Vec<bool>) -> i32 {
    b(is_set.iter().any(|v| *v))
}

/// Query credential: names only, lowercase exact set; decode error true.
/// Returns -1 decline non-ASCII name.
#[flutter_rust_bridge::frb(sync)]
pub fn model_query_credential_code(names: Vec<String>, decode_error: bool) -> i32 {
    if decode_error {
        return 1;
    }
    for name in &names {
        if !name.is_ascii() {
            return -1;
        }
        let lower = name.to_ascii_lowercase();
        if matches!(lower.as_str(), "api_key" | "token" | "key" | "secret" | "password") {
            return 1;
        }
    }
    0
}

/// Endpoint draft first failure: 1 name, 2 model, 3 api mode, 4 id,
/// 5 https, 6 key, 0 ok, -1 decline. URL and key cross as flags only.
/// scheme: 0 other, 1 https, 2 http.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn model_endpoint_validate_code(
    name: String,
    model: String,
    api_mode: String,
    id_present: bool,
    id: String,
    uri_ok: bool,
    has_scheme: bool,
    scheme: i32,
    host_empty: bool,
    loopback: bool,
    userinfo_present: bool,
    query_credential: bool,
    key_present: bool,
    key_trimmed_len: i32,
    key_has_lf: bool,
) -> i32 {
    if !name.is_ascii() || !model.is_ascii() {
        return -1;
    }
    let name = ascii_trim(&name);
    let model = ascii_trim(&model);
    if name.is_empty() || name.len() > 128 || name.contains(['\r', '\n']) {
        return 1;
    }
    if model.is_empty() || model.len() > 256 {
        return 2;
    }
    if !matches!(
        api_mode.as_str(),
        "" | "chat_completions" | "codex_responses" | "anthropic_messages"
    ) {
        return 3;
    }
    if id_present && !id_shape(&id, 128) {
        return 4;
    }
    if !uri_ok
        || !has_scheme
        || host_empty
        || userinfo_present
        || query_credential
        || !(scheme == 1 || (scheme == 2 && loopback))
    {
        return 5;
    }
    if key_present && key_trimmed_len > 0 && (key_trimmed_len > 4096 || key_has_lf) {
        return 6;
    }
    0
}

fn id_shape(id: &str, max: usize) -> bool {
    !id.is_empty()
        && id.len() <= max
        && id.bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b':' | b'-'))
}

/// Request body include plan: include id, include key.
#[flutter_rust_bridge::frb(sync)]
pub fn model_endpoint_body_plan(id_present: bool, key_trimmed_len: i32) -> Vec<bool> {
    vec![id_present, key_trimmed_len > 0]
}

/// Api mode whitelist code: 0 empty, 1 chat, 2 codex, 3 anthropic, -1 other.
#[flutter_rust_bridge::frb(sync)]
pub fn model_api_mode_code(api_mode: String) -> i32 {
    match api_mode.as_str() {
        "" => 0,
        "chat_completions" => 1,
        "codex_responses" => 2,
        "anthropic_messages" => 3,
        _ => -1,
    }
}

/// Named endpoint row keep flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_named_row_code(
    is_map: bool,
    id_string: bool,
    name_string: bool,
    base_url_string: bool,
    model_string: bool,
) -> i32 {
    b(is_map && id_string && name_string && base_url_string && model_string)
}

/// Response shape: 1 throw responseShape.
#[flutter_rust_bridge::frb(sync)]
pub fn model_response_shape_code(is_list: bool) -> i32 {
    b(!is_list)
}

/// Endpoint test flags: reachable, answered, message present.
#[flutter_rust_bridge::frb(sync)]
pub fn model_endpoint_test_plan(
    reachable_true: bool,
    ok_false: bool,
    message_trim_nonempty: bool,
) -> Vec<bool> {
    vec![reachable_true && !ok_false, reachable_true, message_trim_nonempty]
}

/// Provider account row: id shape plus name string.
#[flutter_rust_bridge::frb(sync)]
pub fn model_account_row_code(is_map: bool, id: String, name_string: bool) -> i32 {
    let id_ok = !id.is_empty()
        && id.len() <= 128
        && id.bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-');
    b(is_map && id_ok && name_string)
}

/// Logged in flag.
#[flutter_rust_bridge::frb(sync)]
pub fn model_logged_in_code(status_is_map: bool, logged_in_true: bool) -> i32 {
    b(status_is_map && logged_in_true)
}

/// Bounded int from string, Dart tryParse ASCII parity.
/// Returns vec empty decline non-ASCII, [0] null, [1, value] kept.
#[flutter_rust_bridge::frb(sync)]
pub fn model_bounded_int_plan(text: String, max: i32) -> Vec<i32> {
    if !text.is_ascii() {
        return Vec::new();
    }
    match parse_dart_int(&text) {
        Some(value) if value >= 1 && value <= i64::from(max) => vec![1, value as i32],
        _ => vec![0],
    }
}

fn parse_dart_int(text: &str) -> Option<i64> {
    let trimmed = ascii_trim(text);
    if trimmed.is_empty() {
        return None;
    }
    let (sign, rest) = match trimmed.as_bytes()[0] {
        b'+' => (1i64, &trimmed[1..]),
        b'-' => (-1i64, &trimmed[1..]),
        _ => (1i64, trimmed),
    };
    if rest.is_empty() {
        return None;
    }
    let value = if let Some(hex) = rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X")) {
        if hex.is_empty() || !hex.bytes().all(|c| c.is_ascii_hexdigit()) {
            return None;
        }
        i64::from_str_radix(hex, 16).ok()?
    } else {
        if !rest.bytes().all(|c| c.is_ascii_digit()) {
            return None;
        }
        rest.parse::<i64>().ok()?
    };
    sign.checked_mul(value)
}

/// Delegation effort code: level index or -1, -2 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn model_delegation_effort_code(effort: String, present: bool) -> i32 {
    if !present {
        return -1;
    }
    if !effort.is_ascii() {
        return -2;
    }
    effort_index(&ascii_trim(&effort).to_ascii_lowercase())
}

/// Limits patch: 1 limitsRequired, 2 knownEffort, 0 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn model_limits_patch_code(
    iterations_present: bool,
    children_present: bool,
    timeout_present: bool,
    effort_present: bool,
    effort: String,
) -> i32 {
    if !iterations_present || !children_present || !timeout_present {
        return 1;
    }
    if effort_present && effort_index(&effort) < 0 {
        return 2;
    }
    0
}

/// Route row: 1 routeRequired, 2 knownEffort, 0 ok, -1 decline.
/// Duplicate and default checks stay with Dart set over trimmed names
/// returned by model_route_name_plan.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_row_code(name: String, model: String, effort: String, effort_present: bool) -> i32 {
    if !name.is_ascii() || !model.is_ascii() || !effort.is_ascii() {
        return -1;
    }
    let name = ascii_trim(&name);
    let model = ascii_trim(&model);
    if !id_shape(name, 64) || model.is_empty() {
        return 1;
    }
    if effort_present {
        let effort = ascii_trim(&effort).to_ascii_lowercase();
        if !effort.is_empty() && effort_index(&effort) < 0 {
            return 2;
        }
    }
    0
}

/// Trimmed route name plan, None decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_trim_plan(value: String) -> Option<String> {
    if !value.is_ascii() {
        return None;
    }
    Some(ascii_trim(&value).to_string())
}

/// Route effort action: 0 remove, 1 set normalized, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_effort_plan(effort: String, present: bool) -> Option<String> {
    if !present {
        return Some(String::new());
    }
    if !effort.is_ascii() {
        return None;
    }
    Some(ascii_trim(&effort).to_ascii_lowercase())
}

/// Mixture gate: 1 policy, 2 missing, 3 slots, 0 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn model_mixture_code(
    policy: String,
    presets_is_map: bool,
    active_nonempty: bool,
    active_preset_is_map: bool,
    aggregator_complete: bool,
    references_empty: bool,
    any_reference_incomplete: bool,
) -> i32 {
    if policy != "loud" && policy != "silent" {
        return 1;
    }
    if !presets_is_map || !active_nonempty || !active_preset_is_map {
        return 2;
    }
    if !aggregator_complete || references_empty || any_reference_incomplete {
        return 3;
    }
    0
}

/// Slot complete flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_slot_complete_code(provider_nonempty: bool, model_nonempty: bool) -> i32 {
    b(provider_nonempty && model_nonempty)
}

/// Charge ready flags.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn model_charge_ready_code(
    ok: bool,
    logged_in: bool,
    can_charge: bool,
    cli_billing: bool,
    payment_method_is_map: bool,
    card_is_map: bool,
) -> i32 {
    b(ok && logged_in && can_charge && cli_billing && (payment_method_is_map || card_is_map))
}

/// Credits purchasable: ready plus preset string lengths.
#[flutter_rust_bridge::frb(sync)]
pub fn model_credits_code(ready: bool, presets_is_list: bool, preset_lens: Vec<i32>) -> i32 {
    b(ready && presets_is_list && preset_lens.iter().any(|len| *len > 0))
}

/// Auto reload editable.
#[flutter_rust_bridge::frb(sync)]
pub fn model_auto_reload_code(
    ready: bool,
    reload_is_map: bool,
    card_is_map: bool,
    kind_distinct: bool,
) -> i32 {
    b(ready && !(reload_is_map && card_is_map && kind_distinct))
}

/// Billing portal: 1 use uri, 0 fallback. Flags only, URL stays Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn model_portal_code(
    uri_ok: bool,
    has_scheme: bool,
    scheme_https: bool,
    host_empty: bool,
    userinfo_present: bool,
    query_credential: bool,
) -> i32 {
    b(uri_ok && has_scheme && scheme_https && !host_empty && !userinfo_present && !query_credential)
}

/// Plan commit effect exact.
#[flutter_rust_bridge::frb(sync)]
pub fn model_plan_commit_code(effect: String) -> i32 {
    b(effect == "scheduled")
}

/// Plans change in app flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_plans_change_code(can_change: bool, context_team: bool) -> i32 {
    b(can_change && !context_team)
}

/// Charge status: 0 unknown, 1 pending, 2 failed, 3 settled.
#[flutter_rust_bridge::frb(sync)]
pub fn model_charge_status_code(ok_false: bool, error: String, status: String) -> i32 {
    if ok_false {
        if matches!(
            error.as_str(),
            "insufficient_scope" | "remote_spending_revoked" | "session_revoked"
        ) {
            return 0;
        }
        if is_retry_error(&error) {
            return 1;
        }
        return 2;
    }
    match status.as_str() {
        "settled" => 3,
        "failed" => 2,
        _ => 1,
    }
}

fn is_retry_error(error: &str) -> bool {
    matches!(
        error,
        "endpoint_unavailable"
            | "internal_error"
            | "network_error"
            | "rate_limited"
            | "stripe_unavailable"
            | "temporarily_unavailable"
    )
}

/// Charge wait ms plan: -1 decline non-finite or huge.
#[flutter_rust_bridge::frb(sync)]
pub fn model_charge_wait_plan(ok_false: bool, error: String, seconds: f64, seconds_ok: bool) -> i32 {
    if !(ok_false && is_retry_error(&error)) {
        return 2000;
    }
    let seconds = if seconds_ok { seconds } else { 5.0 };
    if !seconds.is_finite() || seconds.abs() > 1.0e9 {
        return -1;
    }
    let ms = (seconds * 1000.0).round();
    if ms <= 0.0 {
        0
    } else if ms > 30000.0 {
        30000
    } else {
        ms as i32
    }
}

/// Safe billing message: 1 use text, 0 refused. Flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn model_safe_message_code(trimmed_empty: bool, contains_http: bool, trimmed_len: i32) -> i32 {
    b(!trimmed_empty && !contains_http && trimmed_len <= 240)
}

/// Checked session id: 1 ok, 0 throw. Flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn model_session_id_code(trimmed_len: i32, has_whitespace: bool) -> i32 {
    b(trimmed_len > 0 && trimmed_len <= 256 && !has_whitespace)
}

/// Ambiguous charge flags: typed exception false, else any needle flag.
#[flutter_rust_bridge::frb(sync)]
pub fn model_ambiguous_code(is_model_admin_exception: bool, needle_flags: Vec<bool>) -> i32 {
    b(!is_model_admin_exception && needle_flags.iter().any(|v| *v))
}

#[cfg(test)]
mod model_tests {
    use super::*;

    #[test]
    fn model_decisions() {
        assert_eq!(model_effort_clamp_plan(" High ".into(), "low".into()), vec![1, 4, 2]);
        assert_eq!(model_effort_clamp_plan("high".into(), "".into()), vec![0]);
        assert!(model_effort_clamp_plan("é".into(), "low".into()).is_empty());
        assert_eq!(model_preset_save_code("p".into(), "m".into(), true, " HIGH".into()), 2);
        assert_eq!(model_env_key_code("OPENAI_API_KEY".into()), 1);
        assert_eq!(model_env_key_code("openai".into()), 0);
        assert_eq!(model_primary_plan(vec![false, true, true, false, false, true]), vec![1]);
        assert_eq!(model_query_credential_code(vec!["API_KEY".into()], false), 1);
        assert_eq!(model_bounded_int_plan(" 0x10 ".into(), 10000), vec![1, 16]);
        assert_eq!(model_bounded_int_plan("0".into(), 10000), vec![0]);
        assert_eq!(model_charge_status_code(true, "rate_limited".into(), "".into()), 1);
        assert_eq!(model_charge_wait_plan(true, "rate_limited".into(), 2.5, true), 2500);
        assert_eq!(model_charge_wait_plan(false, "".into(), 0.0, false), 2000);
    }

    #[test]
    fn model_endpoint() {
        assert_eq!(
            model_endpoint_validate_code(
                "n".into(), "m".into(), "".into(), false, "".into(),
                true, true, 1, false, false, false, false, false, 0, false,
            ),
            0
        );
        assert_eq!(
            model_endpoint_validate_code(
                "n".into(), "m".into(), "".into(), false, "".into(),
                true, true, 2, false, false, false, false, false, 0, false,
            ),
            5
        );
        assert_eq!(model_route_row_code("r1".into(), "m".into(), " HIGH ".into(), true), 0);
        assert_eq!(model_mixture_code("loud".into(), true, true, true, true, false, false), 0);
    }
}
