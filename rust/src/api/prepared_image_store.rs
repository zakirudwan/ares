//! Stateful decision plans for `prepared_image_store.dart`.
//! Flag/code/count only: target/entry hashes, principal/access-token
//! material, session/submission/admission ids, paths and image text
//! never cross; Dart computes equality/contains/is-check flags with
//! guarded short-circuit and executes every file side effect. A plan
//! of -1 (impossible flag combination) declines to the Dart original.

const MAX_TEXT: i64 = 1024 * 1024;
const MAX_IMAGES: i64 = 10;

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}


plan!(
    /// Principal shape: 0 null (no single-login URL), 1 json
    /// [provider, userId], 2 json + accessToken (unidentifiable
    /// login, including a missing session). has_session is guarded by
    /// has_url, user_id_nonempty by has_session; include_token is the
    /// original `session?.userId?.isNotEmpty != true` under has_url,
    /// so under has_url it is exactly !user_id_nonempty.
    pis_principal_plan(has_url: bool, has_session: bool, user_id_nonempty: bool, include_token: bool) {
        if has_session && !has_url { return -1; }
        if user_id_nonempty && !has_session { return -1; }
        if include_token && !has_url { return -1; }
        if has_url && include_token == user_id_nonempty { return -1; }
        if !has_url { 0 } else if include_token { 2 } else { 1 }
    }
);
plan!(
    /// beforeLegacy: 0 throw, 1 write marker then set _legacy (order
    /// in Dart). legacy is guarded by !adopted.
    pis_before_legacy(adopted: bool, legacy: bool) {
        if legacy && adopted { return -1; }
        i64::from(!adopted && !legacy)
    }
);
plan!(
    /// Canonical receipt shape: 0/1. Every flag is guarded by the
    /// whole preceding chain (ref map, session equality, profile
    /// string/nonempty, result map, admission string/nonempty,
    /// sequence int, epoch int), matching the original && order;
    /// ids themselves never cross.
    pis_canonical(ref_is_map: bool, session_eq: bool, profile_is_string: bool, profile_nonempty: bool, result_is_map: bool, admission_is_string: bool, admission_nonempty: bool, sequence_is_int: bool, epoch_is_int: bool) {
        if session_eq && !ref_is_map { return -1; }
        if profile_is_string && !session_eq { return -1; }
        if profile_nonempty && !profile_is_string { return -1; }
        if result_is_map && !profile_nonempty { return -1; }
        if admission_is_string && !result_is_map { return -1; }
        if admission_nonempty && !admission_is_string { return -1; }
        if sequence_is_int && !admission_nonempty { return -1; }
        if epoch_is_int && !sequence_is_int { return -1; }
        i64::from(epoch_is_int)
    }
);
plan!(
    /// Receipt gate: 0 throw, 1 retire(entry). has_ref/has_session_id
    /// are guarded by result_is_map, session_eq by has_session_id,
    /// submission_eq by result_is_map && !canonical && !legacy,
    /// status_known by every earlier clause passing (the contains is
    /// evaluated last in Dart, as in the original || chain). A
    /// non-null ref that is not canonical throws even when legacy;
    /// canonical/legacy skip the submission check.
    pis_receipt_gate(result_is_map: bool, has_ref: bool, canonical: bool, has_session_id: bool, session_eq: bool, legacy: bool, submission_eq: bool, status_known: bool) {
        if has_ref && !result_is_map { return -1; }
        if canonical && !has_ref { return -1; }
        if has_session_id && !result_is_map { return -1; }
        if session_eq && !has_session_id { return -1; }
        if submission_eq && (!result_is_map || canonical || legacy) { return -1; }
        let earlier_pass = result_is_map
            && !(has_ref && !canonical)
            && !(has_session_id && !session_eq)
            && (canonical || legacy || submission_eq);
        if status_known && !earlier_pass { return -1; }
        i64::from(status_known)
    }
);
plan!(
    /// Availability. Phase 0 (pre-await): flag_a spent-contains,
    /// flag_b preparing-contains guarded by !flag_a; 0 false,
    /// 1 await dir.exists. Phase 1 (post-await): flag_a dir exists,
    /// flag_b spent-marker absent guarded by flag_a; 0 false, 1 true.
    /// Other phases decline. Paths never cross.
    pis_available(phase: i64, flag_a: bool, flag_b: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 && flag_b && flag_a { return -1; }
        if phase == 1 && flag_b && !flag_a { return -1; }
        if phase == 0 { i64::from(!flag_a && !flag_b) } else { i64::from(flag_a && flag_b) }
    }
);
plan!(
    /// supports: 0/1 (1..=10 images, text not slash-led, all images).
    /// text_slash is guarded by the count range, all_images by the
    /// range && !text_slash. A negative count declines.
    pis_supports(count: i64, text_slash: bool, all_images: bool) {
        if count < 0 { return -1; }
        let in_range = (1..=MAX_IMAGES).contains(&count);
        if text_slash && !in_range { return -1; }
        if all_images && (!in_range || text_slash) { return -1; }
        i64::from(all_images)
    }
);
plan!(
    /// Capture gate: 0 throw, 1 capture. text_len is sent as 0 when
    /// supports fails (the original short-circuits before reading
    /// it); any_bad_size is guarded by supports_ok && text_len in
    /// range. A negative text_len declines.
    pis_capture_gate(supports_ok: bool, text_len: i64, any_bad_size: bool) {
        if text_len < 0 { return -1; }
        if text_len > 0 && !supports_ok { return -1; }
        if any_bad_size && (!supports_ok || text_len > MAX_TEXT) { return -1; }
        i64::from(supports_ok && text_len <= MAX_TEXT && !any_bad_size)
    }
);
plan!(
    /// Prepare gate: 0 throw, 1 continue (both lengths <= 1 MiB).
    /// Negative lengths decline; text/prompt never cross.
    pis_prepare_gate(text_len: i64, prompt_len: i64) {
        if text_len < 0 || prompt_len < 0 { return -1; }
        i64::from(text_len <= MAX_TEXT && prompt_len <= MAX_TEXT)
    }
);
plan!(
    /// Prepare staging: 0 throw (published id but staging path is
    /// not the published dir), 1 continue. staging_path_eq is
    /// guarded by has_published_id; path/id never cross.
    pis_prepare_staging(has_published_id: bool, staging_path_eq: bool) {
        if staging_path_eq && !has_published_id { return -1; }
        i64::from(!has_published_id || staging_path_eq)
    }
);
plan!(
    /// Read images: 0 throw, 1 construct entry (1..=10 images).
    /// A negative count declines.
    pis_read_images(count: i64) {
        if count < 0 { return -1; }
        i64::from((1..=MAX_IMAGES).contains(&count))
    }
);
plan!(
    /// copyOnly. Phase 0: flag is data copyOnly == true; 1 true
    /// without awaiting, 0 await the legacy marker. Phase 1: flag
    /// is legacy-marker exists; 0/1 is the copyOnly value. Other
    /// phases decline.
    pis_copy_only(phase: i64, flag: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        i64::from(flag)
    }
);
plan!(
    /// Restore final: 0 return null (finally cleanup), 1 success
    /// (files.clear, return out). still_empty is guarded by
    /// available (the callback runs only after the await, and only
    /// when available).
    pis_restore_final(available: bool, still_empty: bool) {
        if still_empty && !available { return -1; }
        i64::from(available && still_empty)
    }
);
plan!(
    /// File match: 0/1. hash_eq is guarded by length_eq (the hash
    /// is computed in Dart only when lengths match; it never
    /// crosses).
    pis_matches(length_eq: bool, hash_eq: bool) {
        if hash_eq && !length_eq { return -1; }
        i64::from(hash_eq)
    }
);
plan!(
    /// Adopt bound check per draft: 0 throw, 1 continue.
    /// bound_eq is guarded by has_bound; the target key never
    /// crosses.
    pis_adopt_bound(has_bound: bool, bound_eq: bool) {
        if bound_eq && !has_bound { return -1; }
        i64::from(!has_bound || bound_eq)
    }
);
plan!(
    /// Adopt prior check: 0 return null, 1 per-draft loop.
    /// target_eq is guarded by has_prior, text_eq by target_eq,
    /// copy_only by text_eq, count_eq by text_eq && !copy_only.
    pis_adopt_prior(has_prior: bool, target_eq: bool, text_eq: bool, copy_only: bool, count_eq: bool) {
        if target_eq && !has_prior { return -1; }
        if text_eq && !target_eq { return -1; }
        if copy_only && !text_eq { return -1; }
        if count_eq && (!text_eq || copy_only) { return -1; }
        i64::from(count_eq)
    }
);
plan!(
    /// Adopt per draft: 0 return null, 1 continue. index_eq is
    /// guarded by identical_entry, matches by both (the hash check
    /// is awaited in Dart only then).
    pis_adopt_draft(identical_entry: bool, index_eq: bool, matches: bool) {
        if index_eq && !identical_entry { return -1; }
        if matches && !(identical_entry && index_eq) { return -1; }
        i64::from(matches)
    }
);
plan!(
    /// Adopt final. Phase 0: flag available; 0 throw, 1 await the
    /// legacy marker. Phase 1: flag legacy-marker exists; 0 adopt,
    /// 1 throw. Other phases decline.
    pis_adopt_final(phase: i64, flag: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 { i64::from(flag) } else { i64::from(flag) }
    }
);
plan!(
    /// Retire rename-failure catch: 0 remove _spent + return,
    /// 1 rethrow. spent_exists is guarded by dir_exists.
    pis_retire_catch(dir_exists: bool, spent_exists: bool) {
        if spent_exists && !dir_exists { return -1; }
        i64::from(dir_exists && !spent_exists)
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn principal_legacy_canonical() {
        assert_eq!(pis_principal_plan(false, false, false, false), 0);
        assert_eq!(pis_principal_plan(true, true, true, false), 1);
        assert_eq!(pis_principal_plan(true, false, false, true), 2);
        assert_eq!(pis_principal_plan(true, true, false, true), 2);
        assert_eq!(pis_principal_plan(true, true, true, true), -1);
        assert_eq!(pis_before_legacy(false, false), 1);
        assert_eq!(pis_before_legacy(true, false), 0);
        assert_eq!(pis_before_legacy(true, true), -1);
        assert_eq!(pis_canonical(true, true, true, true, true, true, true, true, true), 1);
        assert_eq!(pis_canonical(true, true, true, true, true, true, true, true, false), 0);
        assert_eq!(pis_canonical(true, false, false, false, false, false, false, false, false), 0);
        assert_eq!(pis_canonical(false, true, false, false, false, false, false, false, false), -1);
    }

    #[test]
    fn receipt_and_available() {
        // Canonical path skips submission; legacy too; plain needs it.
        assert_eq!(pis_receipt_gate(true, true, true, false, false, false, false, true), 1);
        assert_eq!(pis_receipt_gate(true, false, false, false, false, true, false, true), 1);
        assert_eq!(pis_receipt_gate(true, false, false, true, true, false, true, true), 1);
        assert_eq!(pis_receipt_gate(true, true, false, false, false, true, false, false), 0);
        assert_eq!(pis_receipt_gate(true, false, false, false, false, false, false, false), 0);
        assert_eq!(pis_receipt_gate(false, false, false, false, false, false, false, false), 0);
        assert_eq!(pis_receipt_gate(true, false, false, false, false, false, false, true), -1);
        assert_eq!(pis_available(0, false, false), 1);
        assert_eq!(pis_available(0, true, false), 0);
        assert_eq!(pis_available(0, true, true), -1);
        assert_eq!(pis_available(1, true, true), 1);
        assert_eq!(pis_available(1, false, true), -1);
        assert_eq!(pis_available(2, false, false), -1);
    }

    #[test]
    fn supports_capture_prepare_read() {
        assert_eq!(pis_supports(1, false, true), 1);
        assert_eq!(pis_supports(10, false, true), 1);
        assert_eq!(pis_supports(11, false, false), 0);
        assert_eq!(pis_supports(0, false, false), 0);
        assert_eq!(pis_supports(2, true, false), 0);
        assert_eq!(pis_supports(-1, false, false), -1);
        assert_eq!(pis_supports(11, true, false), -1);
        assert_eq!(pis_capture_gate(true, 10, false), 1);
        assert_eq!(pis_capture_gate(true, MAX_TEXT + 1, false), 0);
        assert_eq!(pis_capture_gate(false, 0, false), 0);
        assert_eq!(pis_capture_gate(false, 5, false), -1);
        assert_eq!(pis_prepare_gate(MAX_TEXT, MAX_TEXT), 1);
        assert_eq!(pis_prepare_gate(MAX_TEXT + 1, 0), 0);
        assert_eq!(pis_prepare_gate(-1, 0), -1);
        assert_eq!(pis_prepare_staging(false, false), 1);
        assert_eq!(pis_prepare_staging(true, false), 0);
        assert_eq!(pis_prepare_staging(false, true), -1);
        assert_eq!(pis_read_images(10), 1);
        assert_eq!(pis_read_images(11), 0);
        assert_eq!(pis_read_images(-1), -1);
    }

    #[test]
    fn copy_restore_matches_adopt_retire() {
        assert_eq!(pis_copy_only(0, true), 1);
        assert_eq!(pis_copy_only(1, false), 0);
        assert_eq!(pis_copy_only(2, true), -1);
        assert_eq!(pis_restore_final(true, true), 1);
        assert_eq!(pis_restore_final(false, true), -1);
        assert_eq!(pis_matches(true, true), 1);
        assert_eq!(pis_matches(false, true), -1);
        assert_eq!(pis_adopt_bound(false, false), 1);
        assert_eq!(pis_adopt_bound(true, false), 0);
        assert_eq!(pis_adopt_prior(true, true, true, false, true), 1);
        assert_eq!(pis_adopt_prior(true, true, true, true, false), 0);
        assert_eq!(pis_adopt_prior(false, false, false, false, true), -1);
        assert_eq!(pis_adopt_draft(true, true, true), 1);
        assert_eq!(pis_adopt_draft(true, false, true), -1);
        assert_eq!(pis_adopt_final(0, true), 1);
        assert_eq!(pis_adopt_final(0, false), 0);
        assert_eq!(pis_adopt_final(1, true), 1);
        assert_eq!(pis_adopt_final(1, false), 0);
        assert_eq!(pis_retire_catch(false, false), 0);
        assert_eq!(pis_retire_catch(true, true), 0);
        assert_eq!(pis_retire_catch(true, false), 1);
        assert_eq!(pis_retire_catch(false, true), -1);
    }
}
