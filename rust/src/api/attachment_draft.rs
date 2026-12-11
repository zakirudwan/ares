//! Decision plans for `attachment_draft_service.dart`.
//! Flag/code/count only: paths, names, media types, refs and bytes never
//! cross; Dart computes equality/regex flags and executes every effect.
//! A plan of -1 (impossible flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 throw before submit, 1 submit refs.
    adrf_submit_refs(refs_len: i64, snapshot_len: i64) {
        if refs_len < 0 || snapshot_len < 0 || refs_len > snapshot_len { return -1; }
        i64::from(refs_len == snapshot_len)
    }
);
plan!(
    /// 0 throw empty/unreadable, 1 throw over 64 MiB, 2 continue.
    adrf_prepare_image_stat(is_file: bool, size: i64) {
        if size < 0 { return -1; }
        if !is_file || size <= 0 { 0 } else if size > 67_108_864 { 1 } else { 2 }
    }
);
plan!(
    /// Mode 0 remote, 1 rest. 0 throw rest too large,
    /// 1 ensure aggregate remote, 2 continue rest.
    adrf_prepare_image_post(mode_code: i64, output_len: i64) {
        if !(0..=1).contains(&mode_code) || output_len < 0 { return -1; }
        if mode_code == 1 && output_len > 696_320 { 0 }
        else if mode_code == 0 { 1 } else { 2 }
    }
);
plan!(
    /// 0 throw limit, 1 write cache and prepare image.
    adrf_preview_crop(png_len: i64) {
        if png_len < 0 { return -1; }
        i64::from(png_len > 0 && png_len <= 4_194_304)
    }
);
plan!(
    /// 0 throw empty, 1 throw too large, 2 aggregate and copy.
    adrf_generic_stat(is_file: bool, size: i64, max_file: i64) {
        if size < 0 { return -1; }
        if !is_file || size <= 0 { 0 } else if size > max_file { 1 } else { 2 }
    }
);
plan!(
    /// Phase 0 text length, phase 1 encoded bytes length.
    /// 0 throw, 1 continue.
    adrf_pasted_phase(phase: i64, len: i64) {
        if !(0..=1).contains(&phase) || len < 0 { return -1; }
        if phase == 1 && len == 0 { return -1; }
        if phase == 0 {
            i64::from(len > 0 && len <= 16_777_216)
        } else {
            i64::from(len <= 16_777_216)
        }
    }
);
plan!(
    /// 0 throw count, 1 throw total, 2 check each draft.
    adrf_validate_remote(count: i64, total: i64, max_total: i64) {
        if count < 0 { return -1; }
        if count > 10 { 0 } else if total > max_total { 1 } else { 2 }
    }
);
plan!(
    /// Kind 0 image, 1 generic. 0 throw generic too large,
    /// 1 throw unsanitized image, 2 ok.
    adrf_validate_draft(kind_code: i64, byte_len: i64, max_file: i64, sanitized: bool) {
        if !(0..=1).contains(&kind_code) { return -1; }
        if kind_code == 1 && byte_len > max_file { 0 }
        else if kind_code == 0 && !sanitized { 1 } else { 2 }
    }
);
plan!(
    /// 0 throw count/bad, 1 throw size, 2 ok.
    adrf_validate_rest(count: i64, any_bad: bool, single_len: i64) {
        if count < 0 { return -1; }
        if any_bad && count > 1 { return -1; }
        if single_len != 0 && count != 1 { return -1; }
        if count > 1 || any_bad { 0 }
        else if count == 1 && single_len > 696_320 { 1 } else { 2 }
    }
);
plan!(
    /// 0 return false, 1 remove and insert.
    adrf_move(count: i64, from_index: i64, offset: i64) {
        if count < 0 { return -1; }
        let Some(to_index) = from_index.checked_add(offset) else { return -1; };
        i64::from(
            offset != 0
                && from_index >= 0
                && from_index < count
                && to_index >= 0
                && to_index < count,
        )
    }
);
plan!(
    /// Status 0 ready, 1 uploading, 2 attached, 3 failed.
    /// 0 upload one, 1 reuse old receipt.
    adrf_upload_skip(status_code: i64, ref_nonempty: bool) {
        if !(0..=3).contains(&status_code) { return -1; }
        if ref_nonempty && status_code != 2 { return -1; }
        i64::from(status_code == 2 && ref_nonempty)
    }
);
plan!(
    /// 0 safe name, 1 sensitive name. Chained flags, at most one true.
    adrf_sensitive_name(empty: bool, env_bad: bool, rc_file: bool, key_extension: bool, id_key_regex: bool) {
        let flags = [empty, env_bad, rc_file, key_extension, id_key_regex];
        if flags.iter().filter(|flag| **flag).count() > 1 { return -1; }
        i64::from(flags.iter().any(|flag| *flag))
    }
);
plan!(
    /// Phase 0 slot count, phase 1 aggregate bytes. 0 throw, 1 ok.
    adrf_remote_budget(phase: i64, count_or_current: i64, candidate: i64, max_total: i64) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 {
            if count_or_current < 0 || candidate != 0 || max_total != 0 { return -1; }
            return i64::from(count_or_current < 10);
        }
        if candidate < 0 { return -1; }
        let Some(total) = count_or_current.checked_add(candidate) else { return -1; };
        i64::from(total <= max_total)
    }
);
plan!(
    /// 0 Dart inline, 1 Rust sanitizer, 2 Dart isolate.
    adrf_sanitize_route(byte_len: i64, animated: bool) {
        if byte_len < 0 { return -1; }
        if animated && byte_len < 262_144 { return -1; }
        if byte_len <= 65_536 { 0 }
        else if byte_len >= 262_144 && !animated { 1 } else { 2 }
    }
);
plan!(
    /// 0 throw decode, 1 throw dimensions, 2 decode all frames,
    /// 3 decode frame zero.
    adrf_sanitize_info(has_info: bool, width: i64, height: i64, num_frames: i64) {
        if width < 0 || height < 0 || num_frames < 0 { return -1; }
        if !has_info && (width != 0 || height != 0 || num_frames != 0) { return -1; }
        if !has_info { return 0; }
        let pixels = width.checked_mul(height);
        let bad = width <= 0
            || height <= 0
            || width > 32_768
            || height > 32_768
            || !matches!(pixels, Some(p) if p <= 50_000_000);
        if bad { 1 } else if num_frames > 1 { 2 } else { 3 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn limits() {
        assert_eq!(adrf_submit_refs(2, 2), 1);
        assert_eq!(adrf_submit_refs(3, 2), -1);
        assert_eq!(adrf_prepare_image_stat(true, 67_108_865), 1);
        assert_eq!(adrf_prepare_image_post(1, 696_321), 0);
        assert_eq!(adrf_prepare_image_post(0, 696_321), 1);
        assert_eq!(adrf_preview_crop(4_194_304), 1);
        assert_eq!(adrf_generic_stat(true, 10, 9), 1);
        assert_eq!(adrf_pasted_phase(1, 0), -1);
        assert_eq!(adrf_validate_remote(11, 0, 10), 0);
        assert_eq!(adrf_validate_draft(0, 0, 10, false), 1);
        assert_eq!(adrf_validate_rest(1, false, 696_321), 1);
    }

    #[test]
    fn moves_uploads_sanitize() {
        assert_eq!(adrf_move(3, 0, 2), 1);
        assert_eq!(adrf_move(3, 0, 0), 0);
        assert_eq!(adrf_move(3, i64::MAX, 1), -1);
        assert_eq!(adrf_upload_skip(2, true), 1);
        assert_eq!(adrf_sensitive_name(false, true, false, false, false), 1);
        assert_eq!(adrf_remote_budget(0, 10, 0, 0), 0);
        assert_eq!(adrf_remote_budget(1, 90, 10, 100), 1);
        assert_eq!(adrf_sanitize_route(65_536, false), 0);
        assert_eq!(adrf_sanitize_route(262_144, false), 1);
        assert_eq!(adrf_sanitize_route(262_144, true), 2);
        assert_eq!(adrf_sanitize_info(true, 8000, 6250, 2), 2);
        assert_eq!(adrf_sanitize_info(false, 1, 0, 0), -1);
    }
}
