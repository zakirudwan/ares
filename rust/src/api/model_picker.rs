//! Model picker visibility decisions from
//! `lib/core/services/model_picker_visibility.dart`.
//!
//! Preferences storage and picker UI stay Dart. These decisions are
//! Rust-only exact-oracle checks: a native failure, a decline or
//! out-of-range code, or a malformed result is a fail-loud plan error
//! (`_MpvPlanError` throws in Dart) — it does not fall back to
//! a Dart original at that layer, though a caller catching
//! generically may still fall back. The `-1` visibility code is a
//! legitimate "none" value, not a decline.

/// Dart `ProviderVisibility.fromStorage`: 1 show, 2 hide, -1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_visibility_code(value: String) -> i32 {
    match value.as_str() {
        "show" => 1,
        "hide" => 2,
        _ => -1,
    }
}

/// Dart `ModelPickerVisibilityStore.identityOf`: JSON pair of the
/// connection id and the trimmed gateway profile.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_identity(connection_id: String, profile: Option<String>) -> String {
    let profile = profile.unwrap_or_default();
    serde_json::to_string(&[connection_id, profile.trim().to_string()])
        .unwrap_or_default()
}

/// Dart `ModelPickerVisibilityStore.keyFor`, including
/// `Uri.encodeComponent` percent-encoding.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_key(identity: String) -> String {
    let mut encoded = String::new();
    for byte in identity.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'!'
            | b'~' | b'*' | b'\'' | b'(' | b')' => encoded.push(byte as char),
            _ => encoded.push_str(&format!("%{byte:02X}")),
        }
    }
    format!("model_picker_visibility.v1.{encoded}")
}

// mpv_* decisions: flag/code/count only. Slug/model/name/identity/key text,
// equality, contains, trim, toString and casts stay Dart. Choice codes are
// explicit Dart switches: 0 automatic, 1 show, 2 hide (never enum index).
macro_rules! mpv_bool { ($name:ident, $($a:ident),+; $body:expr) => {
    #[flutter_rust_bridge::frb(sync)]
    pub fn $name($($a: bool),+) -> bool { $body }
}}
macro_rules! mpv_code { ($name:ident, $($a:ident : $t:ty),+; $body:expr) => {
    #[flutter_rust_bridge::frb(sync)]
    pub fn $name($($a: $t),+) -> i64 { $body }
}}
mpv_bool!(mpv_is_empty, providers_empty, hidden_empty; providers_empty && hidden_empty);
mpv_code!(mpv_choice_code, present: bool, stored_code: i64; if present { stored_code } else { 0 });
mpv_code!(mpv_shown_provider, choice_code: i64; i64::from(choice_code == 1));
mpv_code!(mpv_with_provider_code, choice_code: i64; i64::from(choice_code != 0));
mpv_code!(mpv_with_model_hidden_code, hidden: bool; i64::from(hidden));
mpv_bool!(mpv_forget_pair_kept, provider_eq; !provider_eq);
mpv_code!(mpv_to_json_provider_kept, choice_code: i64; i64::from(choice_code != 0));
mpv_bool!(mpv_from_json_provider_accept, slug_is_string, slug_trim_nonempty, choice_present; slug_is_string && slug_trim_nonempty && choice_present);
mpv_bool!(mpv_from_json_hidden_accept, pair_is_list, first_is_string, second_is_string, first_nonempty, second_nonempty; pair_is_list && first_is_string && second_is_string && first_nonempty && second_nonempty);
mpv_code!(mpv_from_json_hidden_len_code, pair_len: i64; i64::from(pair_len == 2));
mpv_code!(mpv_read_code, raw_present: bool, raw_empty: bool; i64::from(raw_present && !raw_empty));
mpv_code!(mpv_save_code, is_empty: bool; i64::from(!is_empty));
mpv_code!(mpv_save_verify_code, is_empty: bool, readback_present: bool, set_ok: bool, readback_eq: bool;
    i64::from(if is_empty { !readback_present } else { set_ok && readback_eq }));
mpv_code!(mpv_slug_source_code, slug_present: bool, id_present: bool;
    if slug_present { 1 } else if id_present { 2 } else { 0 });
mpv_bool!(mpv_inventory_row_accept, row_is_map, slug_empty, slug_seen; row_is_map && !slug_empty && !slug_seen);
mpv_code!(mpv_name_code, name_present: bool, name_empty: bool; i64::from(name_present && !name_empty));
mpv_code!(mpv_authenticated_code, is_bool: bool, value: bool; if is_bool { i64::from(value) } else { -1 });
mpv_bool!(mpv_trust_authenticated, confirmed, explicit_slugs_present, explicit_contains;
    confirmed && (!explicit_slugs_present || explicit_contains));
mpv_code!(mpv_configured_reason_code, user_defined_true: bool, current_true: bool, source_code: i64, trust: bool, authenticated_is_false: bool;
    if user_defined_true { 1 } else if current_true { 2 } else if source_code == 1 { 3 }
    else if source_code == 2 { 4 } else if trust && !authenticated_is_false { 5 } else { 0 });
mpv_code!(mpv_model_id_source_code, is_string: bool, is_map: bool, id_present: bool, model_present: bool, name_present: bool;
    if is_string { 1 } else if !is_map { 0 } else if id_present { 2 } else if model_present { 3 } else if name_present { 4 } else { 0 });
mpv_bool!(mpv_model_id_accept, id_nonempty, already_contains; id_nonempty && !already_contains);
mpv_code!(mpv_load_code, confirmed: bool, every_provider: bool, wanted_nonempty: bool;
    if !confirmed { 0 } else if every_provider || wanted_nonempty { 2 } else { 1 });
mpv_bool!(mpv_explicit_slug_kept, row_is_map, slug_empty; row_is_map && !slug_empty);
mpv_bool!(mpv_extra_row_accept, row_is_map, explicit_contains, every_provider, wanted_contains;
    row_is_map && !explicit_contains && (every_provider || wanted_contains));
mpv_bool!(mpv_merge_extra, extra_nonempty; extra_nonempty);
mpv_code!(mpv_filter_base_code, auto_configured_empty: bool, automatic_empty: bool, pinned_present: bool;
    i64::from(!(auto_configured_empty || (automatic_empty && !pinned_present))));
mpv_bool!(mpv_pinned_present_code, pinned_present, choices_contains_pinned; pinned_present && choices_contains_pinned);
mpv_bool!(mpv_pair_first_code, seen_contains; !seen_contains);
mpv_bool!(mpv_pair_shown, pair_eq_pinned, base_contains, model_hidden;
    pair_eq_pinned || (base_contains && !model_hidden));
mpv_code!(mpv_pair_shown_choice_code, choice_code: i64, base_contains: bool;
    i64::from(match choice_code { 1 => true, 2 => false, _ => base_contains }));
mpv_bool!(mpv_hidden_by_user, visible_empty, choices_nonempty; visible_empty && choices_nonempty);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn storage_codes_match_dart() {
        assert_eq!(model_picker_visibility_code("show".into()), 1);
        assert_eq!(model_picker_visibility_code("hide".into()), 2);
        assert_eq!(model_picker_visibility_code("automatic".into()), -1);
    }

    #[test]
    fn identity_and_key_match_dart() {
        assert_eq!(
            model_picker_identity("c1".into(), Some(" prof ".into())),
            "[\"c1\",\"prof\"]"
        );
        assert_eq!(model_picker_identity("c1".into(), None), "[\"c1\",\"\"]");
        assert_eq!(
            model_picker_key("[\"c1\",\"\"]".into()),
            "model_picker_visibility.v1.%5B%22c1%22%2C%22%22%5D"
        );
    }

    #[test]
    fn mpv_decisions_truth_tables() {
        for bits in 0..64u32 {
            let b = |i: u32| bits >> i & 1 == 1;
            assert_eq!(mpv_is_empty(b(0), b(1)), b(0) && b(1));
            assert_eq!(mpv_trust_authenticated(b(0), b(1), b(2)), b(0) && (!b(1) || b(2)));
            assert_eq!(mpv_extra_row_accept(b(0), b(1), b(2), b(3)), b(0) && !b(1) && (b(2) || b(3)));
            assert_eq!(mpv_pair_shown(b(0), b(1), b(2)), b(0) || (b(1) && !b(2)));
            assert_eq!(mpv_filter_base_code(b(0), b(1), b(2)) == 1, !(b(0) || (b(1) && !b(2))));
            assert_eq!(mpv_save_verify_code(b(0), b(1), b(2), b(3)) == 1,
                if b(0) { !b(1) } else { b(2) && b(3) });
        }
        // Reason priority: userDefined > current > local > virtual > explicit.
        assert_eq!(mpv_configured_reason_code(true, true, 1, true, false), 1);
        assert_eq!(mpv_configured_reason_code(false, true, 1, true, true), 2);
        assert_eq!(mpv_configured_reason_code(false, false, 1, true, false), 3);
        assert_eq!(mpv_configured_reason_code(false, false, 2, true, false), 4);
        assert_eq!(mpv_configured_reason_code(false, false, 0, true, false), 5);
        assert_eq!(mpv_configured_reason_code(false, false, 0, true, true), 0);
        assert_eq!(mpv_configured_reason_code(false, false, 0, false, false), 0);
        // Slug '' present does not fall back to id (present flags, Dart side).
        assert_eq!(mpv_slug_source_code(true, true), 1);
        assert_eq!(mpv_slug_source_code(false, true), 2);
        assert_eq!(mpv_slug_source_code(false, false), 0);
        assert_eq!(mpv_model_id_source_code(false, true, false, false, true), 4);
        assert_eq!(mpv_model_id_source_code(false, false, true, true, true), 0);
        assert_eq!(mpv_authenticated_code(false, true), -1);
        assert_eq!(mpv_load_code(false, true, true), 0);
        assert_eq!(mpv_load_code(true, false, false), 1);
        assert_eq!(mpv_load_code(true, false, true), 2);
        assert_eq!(mpv_pair_shown_choice_code(1, false), 1);
        assert_eq!(mpv_pair_shown_choice_code(2, true), 0);
        assert_eq!(mpv_pair_shown_choice_code(0, true), 1);
    }
}
