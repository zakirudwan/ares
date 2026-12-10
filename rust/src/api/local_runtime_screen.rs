//! Pure plan/status decisions from `local_runtime_screen.dart`.
//! Only flags, codes and counts cross; paths, hashes, model ids/names,
//! filenames and error text stay in Dart.

/// Pinned model must exist before import.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_model_missing(has_model: bool) -> bool { !has_model }
/// Picked source path usable (path itself stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_source_usable(has_path: bool, path_len: i64) -> bool { has_path && path_len > 0 }
/// Byte count matches expected size.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_size_matches(actual: i64, expected: i64) -> bool { actual == expected }
/// Checksum equality result (hashes compared in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_checksum_matches(equal: bool) -> bool { equal }
/// Destination already installed blocks import.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_destination_blocks(exists: bool) -> bool { exists }
/// Apply async result only when mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_apply_mounted(mounted: bool) -> bool { mounted }
/// Select-model result is a failure to surface.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_select_failed(mounted: bool, ok_true: bool) -> bool { mounted && !ok_true }
/// Download result is a failure (paused is not).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_download_failed(ok_true: bool, paused: bool) -> bool { !ok_true && !paused }
/// Error text present to surface (text stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_error_visible(has_error: bool, error_len: i64) -> bool { has_error && error_len > 0 }
/// Start result failure excluding cancellation.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_start_failed(ok: bool, cancelled: bool) -> bool { !ok && !cancelled }
/// Generic ok-flag failure.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_ok_failed(ok_true: bool) -> bool { !ok_true }
/// Load model before binding when installed but not loaded.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_load_before_bind(installed: bool, loaded: bool) -> bool { installed && !loaded }
/// Bind result usable when mounted and saved.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_bind_usable(mounted: bool, has_saved: bool) -> bool { mounted && has_saved }
/// RAM label present for menu suffix.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_ram_label_present(len: i64) -> bool { len > 0 }
/// Byte format code: 0 zero, 1 GiB, 2 MB, 3 KB.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_format_bytes_code(bytes: i64) -> i64 {
    const GIB: i64 = 1024 * 1024 * 1024;
    const MIB: i64 = 1024 * 1024;
    if bytes <= 0 { 0 } else if bytes >= GIB { 1 } else if bytes >= MIB { 2 } else { 3 }
}
/// Side padding milli-units: max(20, (width-640)/2).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_side_padding_milli(width_milli: i64) -> i64 {
    let half = (width_milli - 640_000) / 2;
    if half > 20_000 { half } else { 20_000 }
}
/// Candidate is the selected model (id equality in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_candidate_selected(equal: bool) -> bool { equal }
/// Context length to show: live n_ctx when positive else recommended.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_context_length(n_ctx: i64, recommended: i64) -> i64 {
    if n_ctx > 0 { n_ctx } else { recommended }
}
/// Revision needs truncation to 8 chars.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_revision_truncate(len: i64) -> bool { len > 8 }
/// Download section visible while downloading or paused.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_download_section(downloading: bool, paused: bool) -> bool { downloading || paused }
/// Download/import actions visible when not installed and not downloading.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_install_actions(installed: bool, downloading: bool) -> bool { !installed && !downloading }
/// Action button enabled when not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_action_enabled(busy: bool) -> bool { !busy }
/// Model picker shown with multiple models and a selection.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_model_picker(model_count: i64, has_model: bool) -> bool { model_count > 1 && has_model }
/// Picker change applies for a new non-null id (ids stay in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_picker_change(has_id: bool, different: bool) -> bool { has_id && different }
/// Storage warning when insufficient and model known.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_storage_warning(sufficient: bool, not_installed: bool) -> bool { !sufficient && not_installed }
/// Memory warning when insufficient.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_memory_warning(sufficient: bool) -> bool { !sufficient }
/// Runtime status code: 0 running, 1 starting, 2 stopping, 3 stopped.
#[flutter_rust_bridge::frb(sync)]
pub fn lrs_status_code(running: bool, starting: bool, stopping: bool) -> i64 {
    if running { 0 } else if starting { 1 } else if stopping { 2 } else { 3 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(lrs_source_usable(true, 3));
        assert!(!lrs_source_usable(false, 3));
        assert!(lrs_download_failed(false, false));
        assert!(!lrs_download_failed(false, true));
        assert_eq!(lrs_format_bytes_code(0), 0);
        assert_eq!(lrs_format_bytes_code(2_147_483_648), 1);
        assert_eq!(lrs_format_bytes_code(5_242_880), 2);
        assert_eq!(lrs_format_bytes_code(2048), 3);
        assert_eq!(lrs_side_padding_milli(390_000), 20_000);
        assert_eq!(lrs_side_padding_milli(1_000_000), 180_000);
        assert_eq!(lrs_context_length(0, 4096), 4096);
        assert_eq!(lrs_status_code(false, true, false), 1);
    }
}
