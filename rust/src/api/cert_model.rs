//! Client-certificate service + model admin decisions. Dart keeps files,
//! parsers, SecurityContext, objects, secrets and originals as fallback.
//! No String crosses this module at all: certificate/key/password
//! material, ids, names, paths and error/status text stay in Dart;
//! only flags/indexes/lengths/codes cross.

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

/// PEM header block valid: Dart regex is authoritative; header text
/// never crosses. Empty header cannot match the `+` regex.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_pem_header_code(header_empty: bool, header_valid: bool) -> i32 {
    if header_empty && header_valid {
        return -1;
    }
    b(header_valid)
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

/// Within path: Dart normalizes both paths and computes equality /
/// under-parent-plus-separator; paths never cross. Both true is
/// impossible and declines.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_is_within_code(equal: bool, under_parent: bool) -> i32 {
    if equal && under_parent {
        return -1;
    }
    b(equal || under_parent)
}

/// Normalized path strip count: Dart counts trailing separators;
/// path never crosses. Strip keeps at least one char.
#[flutter_rust_bridge::frb(sync)]
pub fn cert_normalize_path_plan(path_len: i32, trailing_sep_count: i32) -> i32 {
    if path_len < 0 || trailing_sep_count < 0 || trailing_sep_count > path_len {
        return -1;
    }
    if path_len <= 1 {
        return 0;
    }
    trailing_sep_count.min(path_len - 1)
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
        assert_eq!(cert_pem_header_code(false, true), 1);
        assert_eq!(cert_pem_header_code(false, false), 0);
        assert_eq!(cert_pem_header_code(true, false), 0);
        assert_eq!(cert_pem_header_code(true, true), -1);
        assert_eq!(cert_normalize_path_plan(3, 3), 2);
        assert_eq!(cert_normalize_path_plan(1, 1), 0);
        assert_eq!(cert_normalize_path_plan(0, 0), 0);
        assert_eq!(cert_normalize_path_plan(2, 3), -1);
        assert_eq!(cert_earliest_block_plan(vec![-1, 40, 12, 12]), 2);
        assert_eq!(cert_earliest_block_plan(vec![-1, -1]), -1);
        assert_eq!(cert_pem_pair_reject_code(false, true, true), 1);
        assert_eq!(cert_pem_pair_reject_code(true, true, false), 2);
        assert_eq!(cert_pem_pair_reject_code(true, true, true), 0);
        assert_eq!(cert_is_within_code(false, true), 1);
        assert_eq!(cert_is_within_code(false, false), 0);
        assert_eq!(cert_is_within_code(true, false), 1);
        assert_eq!(cert_is_within_code(true, true), -1);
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

/// Effort clamp: Dart trims/lowercases and indexes levels; effort
/// text never crosses. 1 clamp, 0 none, -1 decline impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_effort_clamp_plan(
    picked_index: i32,
    sent_index: i32,
    sent_empty: bool,
    equal: bool,
) -> i32 {
    if !(-1..=7).contains(&picked_index)
        || !(-1..=7).contains(&sent_index)
        || (sent_empty && sent_index >= 0)
        || (equal && picked_index != sent_index)
        || (!equal && picked_index >= 0 && picked_index == sent_index)
    {
        return -1;
    }
    if sent_empty || equal || picked_index < 0 || sent_index < 0 {
        return 0;
    }
    1
}

/// Preset save: 1 chooseProvider, 2 knownEffort, 0 ok, -1 decline.
/// Dart flags trimmed-empty and exact effort-known; text never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn model_preset_save_code(
    provider_trim_empty: bool,
    model_trim_empty: bool,
    effort_present: bool,
    effort_known: bool,
) -> i32 {
    if !effort_present && effort_known {
        return -1;
    }
    if provider_trim_empty || model_trim_empty {
        return 1;
    }
    if effort_present && !effort_known {
        return 2;
    }
    0
}

/// Preset merge source: 1 new value, 0 previous value.
#[flutter_rust_bridge::frb(sync)]
pub fn model_preset_merge_code(new_present: bool) -> i32 {
    b(new_present)
}

/// Key var: password flag or suffix API key, token, key. Dart computes
/// the suffix flags; the key name never crosses. `_API_KEY` implies
/// `_KEY`; token/key and api-key/token suffixes cannot co-occur.
#[flutter_rust_bridge::frb(sync)]
pub fn model_is_key_var_code(
    is_password: bool,
    suffix_api_key: bool,
    suffix_token: bool,
    suffix_key: bool,
) -> i32 {
    if (suffix_api_key && !suffix_key)
        || (suffix_token && suffix_key)
        || (suffix_api_key && suffix_token)
    {
        return -1;
    }
    b(is_password || suffix_api_key || suffix_token || suffix_key)
}

/// Provider group row keep: Dart flags trimmed-name empty / Other and
/// env-key shape; name and env key never cross.
#[flutter_rust_bridge::frb(sync)]
pub fn model_provider_row_code(
    is_map: bool,
    category_provider: bool,
    name_trimmed_empty: bool,
    name_is_other: bool,
    env_key_valid: bool,
) -> i32 {
    if name_trimmed_empty && name_is_other {
        return -1;
    }
    b(is_map && category_provider && !name_trimmed_empty && !name_is_other && env_key_valid)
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

/// Query credential: Dart flags each query name against the credential
/// set (lowercase exact); names never cross. Decode error rejects.
#[flutter_rust_bridge::frb(sync)]
pub fn model_query_credential_code(name_matches: Vec<bool>, decode_error: bool) -> i32 {
    if decode_error && !name_matches.is_empty() {
        return -1;
    }
    b(decode_error || name_matches.iter().any(|v| *v))
}

/// Endpoint draft first failure: 1 name, 2 model, 3 api mode, 4 id,
/// 5 https, 6 key, 0 ok, -1 decline impossible flags. Dart computes
/// trimmed lengths / CRLF / api-mode known / id shape; name, model,
/// api mode, id, URL and key never cross.
/// scheme: 0 other, 1 https, 2 http.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn model_endpoint_validate_code(
    name_trim_empty: bool,
    name_trimmed_len: i32,
    name_has_crlf: bool,
    model_trim_empty: bool,
    model_trimmed_len: i32,
    api_mode_known: bool,
    id_present: bool,
    id_valid: bool,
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
    if name_trimmed_len < 0
        || model_trimmed_len < 0
        || key_trimmed_len < 0
        || !(0..=2).contains(&scheme)
        || name_trim_empty != (name_trimmed_len == 0)
        || model_trim_empty != (model_trimmed_len == 0)
        || (name_trim_empty && name_has_crlf)
        || (!id_present && id_valid)
        || (scheme != 0 && !has_scheme)
        || (!uri_ok
            && (has_scheme
                || scheme != 0
                || !host_empty
                || loopback
                || userinfo_present
                || query_credential))
        || (loopback && host_empty)
        || (!key_present && (key_trimmed_len != 0 || key_has_lf))
        || (key_trimmed_len == 0 && key_has_lf)
    {
        return -1;
    }
    if name_trimmed_len == 0 || name_trimmed_len > 128 || name_has_crlf {
        return 1;
    }
    if model_trimmed_len == 0 || model_trimmed_len > 256 {
        return 2;
    }
    if !api_mode_known {
        return 3;
    }
    if id_present && !id_valid {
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


/// Request body include plan: include id, include key.
#[flutter_rust_bridge::frb(sync)]
pub fn model_endpoint_body_plan(id_present: bool, key_trimmed_len: i32) -> Vec<bool> {
    vec![id_present, key_trimmed_len > 0]
}

/// Api mode whitelist code: Dart indexes known modes; mode text never
/// crosses. -1 unknown, -2 decline impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn model_api_mode_code(value_is_string: bool, api_mode_index: i32) -> i32 {
    if !(-1..=3).contains(&api_mode_index) || (!value_is_string && api_mode_index != -1) {
        return -2;
    }
    api_mode_index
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

/// Provider account row: Dart flags id shape; id never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn model_account_row_code(
    is_map: bool,
    id_is_string: bool,
    id_valid: bool,
    name_string: bool,
) -> i32 {
    if !id_is_string && id_valid {
        return -1;
    }
    b(is_map && id_valid && name_string)
}

/// Logged in flag.
#[flutter_rust_bridge::frb(sync)]
pub fn model_logged_in_code(status_is_map: bool, logged_in_true: bool) -> i32 {
    b(status_is_map && logged_in_true)
}

/// Bounded int: Dart tryParse is authoritative; text never crosses.
/// [1, value] kept, [0] null, [-1] decline impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_bounded_int_plan(parsed_present: bool, parsed_value: i64, max: i32) -> Vec<i32> {
    if max < 1 || (!parsed_present && parsed_value != 0) {
        return vec![-1];
    }
    if parsed_present && parsed_value >= 1 && parsed_value <= i64::from(max) {
        return vec![1, parsed_value as i32];
    }
    vec![0]
}

/// Delegation effort: Dart indexes trimmed/lowered effort; text never
/// crosses. -1 absent/unknown, -2 decline impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn model_delegation_effort_code(present: bool, effort_index: i32) -> i32 {
    if !(-1..=7).contains(&effort_index) || (!present && effort_index != -1) {
        return -2;
    }
    effort_index
}

/// Limits patch: 1 limitsRequired, 2 knownEffort, 0 ok, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn model_limits_patch_code(
    iterations_present: bool,
    children_present: bool,
    timeout_present: bool,
    effort_present: bool,
    effort_known: bool,
) -> i32 {
    if !effort_present && effort_known {
        return -1;
    }
    if !iterations_present || !children_present || !timeout_present {
        return 1;
    }
    if effort_present && !effort_known {
        return 2;
    }
    0
}

/// Route row: 1 routeRequired, 2 knownEffort, 0 ok, -1 decline.
/// Dart flags trimmed name shape / model empty / effort state; route
/// name, model and effort text never cross. Duplicate check stays Dart
/// between code 1 and code 2 throws.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_row_code(
    name_valid: bool,
    model_trim_empty: bool,
    effort_present: bool,
    effort_trim_empty: bool,
    effort_known: bool,
) -> i32 {
    if (!effort_present && (effort_trim_empty || effort_known))
        || (effort_trim_empty && effort_known)
    {
        return -1;
    }
    if !name_valid || model_trim_empty {
        return 1;
    }
    if effort_present && !effort_trim_empty && !effort_known {
        return 2;
    }
    0
}

/// Trimmed route start index plan: Dart trims and counts leading trim;
/// text never crosses. Returns the substring start index.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_trim_plan(
    raw_len: i32,
    trimmed_len: i32,
    leading_trim_count: i32,
) -> i32 {
    if raw_len < 0
        || trimmed_len < 0
        || leading_trim_count < 0
        || trimmed_len > raw_len
        || (trimmed_len > 0 && leading_trim_count > raw_len - trimmed_len)
        || (trimmed_len == 0 && raw_len > 0 && leading_trim_count != raw_len)
    {
        return -1;
    }
    leading_trim_count
}

/// Route effort action: 0 remove, 1 set normalized (Dart holds the
/// string), -1 decline impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_route_effort_plan(present: bool, normalized_empty: bool) -> i32 {
    if !present && normalized_empty {
        return -1;
    }
    b(present && !normalized_empty)
}

/// Mixture gate: 1 policy, 2 missing, 3 slots, 0 ok, -1 decline.
/// Dart codes policy loud=0 silent=1 other=-1; text never crosses.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn model_mixture_code(
    policy_code: i32,
    presets_is_map: bool,
    active_nonempty: bool,
    active_preset_is_map: bool,
    aggregator_complete: bool,
    references_empty: bool,
    any_reference_incomplete: bool,
) -> i32 {
    if !(-1..=1).contains(&policy_code)
        || (references_empty && any_reference_incomplete)
    {
        return -1;
    }
    if policy_code < 0 {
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

/// Plan commit: Dart flags effect == scheduled; text never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn model_plan_commit_code(effect_is_scheduled: bool) -> i32 {
    b(effect_is_scheduled)
}

/// Plans change in app flags.
#[flutter_rust_bridge::frb(sync)]
pub fn model_plans_change_code(can_change: bool, context_team: bool) -> i32 {
    b(can_change && !context_team)
}

/// Charge status: 0 unknown, 1 pending, 2 failed, 3 settled,
/// -1 decline out-of-range codes. Dart codes error ambiguous=0
/// retry=1 other=2 and status settled=0 failed=1 other=2; error and
/// status text never cross.
#[flutter_rust_bridge::frb(sync)]
pub fn model_charge_status_code(ok_false: bool, error_code: i32, status_code: i32) -> i32 {
    if !(0..=2).contains(&error_code) || !(0..=2).contains(&status_code) {
        return -1;
    }
    if ok_false {
        return match error_code {
            0 => 0,
            1 => 1,
            _ => 2,
        };
    }
    match status_code {
        0 => 3,
        1 => 2,
        _ => 1,
    }
}

/// Charge wait ms plan: -1 decline impossible flags, non-finite or huge
/// seconds on the retry path. Error text never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn model_charge_wait_plan(
    ok_false: bool,
    error_is_retry: bool,
    seconds: f64,
    seconds_ok: bool,
) -> i32 {
    if !seconds_ok && seconds != 0.0 {
        return -1;
    }
    if !(ok_false && error_is_retry) {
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
        assert_eq!(model_effort_clamp_plan(4, 2, false, false), 1);
        assert_eq!(model_effort_clamp_plan(4, -1, true, false), 0);
        assert_eq!(model_effort_clamp_plan(4, 4, false, false), -1);
        assert_eq!(model_preset_save_code(false, false, true, false), 2);
        assert_eq!(model_preset_save_code(true, false, true, false), 1);
        assert_eq!(model_preset_save_code(false, false, false, true), -1);
        assert_eq!(model_is_key_var_code(false, true, false, true), 1);
        assert_eq!(model_is_key_var_code(false, true, false, false), -1);
        assert_eq!(model_is_key_var_code(false, false, true, true), -1);
        assert_eq!(model_provider_row_code(true, true, false, false, true), 1);
        assert_eq!(model_provider_row_code(true, true, true, true, true), -1);
        assert_eq!(model_primary_plan(vec![false, true, true, false, false, true]), vec![1]);
        assert_eq!(model_query_credential_code(vec![false, true], false), 1);
        assert_eq!(model_query_credential_code(vec![], true), 1);
        assert_eq!(model_bounded_int_plan(true, 16, 10000), vec![1, 16]);
        assert_eq!(model_bounded_int_plan(true, 0, 10000), vec![0]);
        assert_eq!(model_bounded_int_plan(false, 5, 10000), vec![-1]);
        assert_eq!(model_delegation_effort_code(true, 4), 4);
        assert_eq!(model_delegation_effort_code(false, 4), -2);
        assert_eq!(model_limits_patch_code(false, true, true, true, false), 1);
        assert_eq!(model_limits_patch_code(true, true, true, true, false), 2);
        assert_eq!(model_charge_status_code(true, 1, 2), 1);
        assert_eq!(model_charge_status_code(true, 0, 0), 0);
        assert_eq!(model_charge_status_code(false, 2, 0), 3);
        assert_eq!(model_charge_status_code(false, 3, 0), -1);
        assert_eq!(model_charge_wait_plan(true, true, 2.5, true), 2500);
        assert_eq!(model_charge_wait_plan(false, false, 0.0, false), 2000);
        assert_eq!(model_charge_wait_plan(true, true, 0.0, false), 5000);
        assert_eq!(model_charge_wait_plan(true, true, 1.0, false), -1);
    }

    #[test]
    fn model_endpoint() {
        assert_eq!(
            model_endpoint_validate_code(
                false, 1, false, false, 1, true, false, false,
                true, true, 1, false, false, false, false, false, 0, false,
            ),
            0
        );
        assert_eq!(
            model_endpoint_validate_code(
                false, 1, false, false, 1, true, false, false,
                true, true, 2, false, false, false, false, false, 0, false,
            ),
            5
        );
        assert_eq!(model_route_row_code(true, false, true, false, true), 0);
        assert_eq!(model_route_row_code(false, false, true, false, false), 1);
        assert_eq!(model_route_trim_plan(5, 1, 2), 2);
        assert_eq!(model_route_trim_plan(3, 0, 2), -1);
        assert_eq!(model_route_effort_plan(true, false), 1);
        assert_eq!(model_route_effort_plan(false, true), -1);
        assert_eq!(model_mixture_code(0, true, true, true, true, false, false), 0);
        assert_eq!(model_mixture_code(-1, true, true, true, true, false, false), 1);
        assert_eq!(model_mixture_code(0, true, true, true, true, true, true), -1);
        assert_eq!(model_plan_commit_code(true), 1);
        assert_eq!(model_api_mode_code(true, 0), 0);
        assert_eq!(model_api_mode_code(true, -1), -1);
        assert_eq!(model_api_mode_code(false, 0), -2);
        assert_eq!(model_account_row_code(true, true, true, true), 1);
        assert_eq!(model_account_row_code(true, false, true, true), -1);
    }
}
