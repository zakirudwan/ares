//! Voice composer + attachment controller decisions. Dart keeps adapters,
//! players, files, channels, objects, secrets and originals as fallback.
//! Transcript text never crosses; non-ASCII declines where Dart Unicode
//! trim/lowercase must stay exact.

fn b(v: bool) -> i32 {
    i32::from(v)
}

/// clearPaused: 1 clear, 0 ignore.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_clear_paused_code(disposed: bool, paused: bool) -> i32 {
    b(!disposed && paused)
}

/// initialize gate: 0 check permission first, 1 initialize directly.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_init_gate_code(request_permission: bool) -> i32 {
    b(request_permission)
}

/// initialize result status: 0 none, 1 unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_init_status_code(available: bool) -> i32 {
    b(!available)
}

/// start gate: 1 start, 0 refuse.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_start_gate_code(disposed: bool, listening: bool, starting: bool) -> i32 {
    b(!disposed && !listening && !starting)
}

/// Generation still current and not disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_current_code(disposed: bool, generation: i32, current: i32) -> i32 {
    b(!disposed && generation == current)
}

/// stop: 0 noop, 1 revoke pending start, 2 join in-flight, 3 stop active.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_stop_code(
    disposed: bool,
    listening: bool,
    starting: bool,
    has_pending_stop: bool,
) -> i32 {
    if disposed {
        return 0;
    }
    if !listening {
        return if starting { 1 } else { 0 };
    }
    if has_pending_stop {
        2
    } else {
        3
    }
}

/// _stopActive finally: 0 ignore, 1 finish+clear, 2 surface stop error.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_stop_finish_code(
    disposed: bool,
    generation: i32,
    current: i32,
    listening: bool,
    accept_results: bool,
    has_error: bool,
) -> i32 {
    if disposed || generation != current {
        return 0;
    }
    if listening || accept_results {
        1
    } else if has_error {
        2
    } else {
        0
    }
}

/// cancel snapshot restore: 1 restore start value.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_cancel_snapshot_code(listening: bool, has_start_value: bool) -> i32 {
    b(listening && has_start_value)
}

/// _handleResult empty transcript: 0 ignore, 1 final while stopping
/// (accept=false), 2 final finish paused=receivedSpeech.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_empty_result_code(
    disposed: bool,
    accept_results: bool,
    is_final: bool,
    stopping: bool,
) -> i32 {
    if disposed || !accept_results || !is_final {
        return 0;
    }
    if stopping {
        1
    } else {
        2
    }
}

/// _handleResult gate for non-empty transcript.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_result_gate_code(disposed: bool, accept_results: bool) -> i32 {
    b(!disposed && accept_results)
}

/// Replacement range still valid.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_range_valid_code(
    has_start: bool,
    has_end: bool,
    start: i32,
    end: i32,
    text_length: i32,
) -> i32 {
    b(has_start && has_end && start >= 0 && end >= start && end <= text_length)
}

/// Separator needed and edge char is not punctuation (Dart classifies).
#[flutter_rust_bridge::frb(sync)]
pub fn vc_separator_code(needs: bool, is_punctuation: bool) -> i32 {
    b(needs && !is_punctuation)
}

/// Non-empty final: 1 stopping (ready status), 2 finish paused.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_final_code(stopping: bool) -> i32 {
    if stopping {
        1
    } else {
        2
    }
}

/// Non-final status refresh: 1 set Listening.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_partial_status_code(awaiting_final: bool, stopping: bool) -> i32 {
    b(!awaiting_final && !stopping)
}

/// _handleStatus: -1 decline non-ASCII, 0 ignore, 1 listening,
/// 2 notlistening (await final), 3 stopped/canceled finish unpaused,
/// 4 done finish paused=receivedSpeech.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_status_code(
    status: String,
    disposed: bool,
    accept_results: bool,
    awaiting_final: bool,
    stopping: bool,
    listening: bool,
) -> i32 {
    if disposed {
        return 0;
    }
    if !status.is_ascii() {
        return -1;
    }
    match status.to_ascii_lowercase().as_str() {
        "listening" => {
            if !accept_results || awaiting_final || stopping {
                0
            } else {
                1
            }
        }
        "notlistening" => {
            if stopping || !listening || !accept_results || awaiting_final {
                0
            } else {
                2
            }
        }
        "stopped" | "canceled" => {
            if stopping || !listening {
                0
            } else {
                3
            }
        }
        "done" => {
            if stopping || !listening {
                0
            } else {
                4
            }
        }
        _ => 0,
    }
}

/// _handleError gate.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_error_code(disposed: bool, listening: bool, accept_results: bool) -> i32 {
    b(!disposed && (listening || accept_results))
}

/// Arm final deadline gate.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_deadline_arm_code(
    has_timer: bool,
    disposed: bool,
    generation: i32,
    current: i32,
) -> i32 {
    b(!has_timer && !disposed && generation == current)
}

/// Final deadline fire gate.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_deadline_fire_code(
    disposed: bool,
    generation: i32,
    current: i32,
    stopping: bool,
    listening: bool,
    awaiting_final: bool,
) -> i32 {
    b(!disposed && generation == current && !stopping && listening && awaiting_final)
}

/// Selection valid as-is (else collapse at end).
#[flutter_rust_bridge::frb(sync)]
pub fn vc_selection_valid_code(
    is_valid: bool,
    start: i32,
    end: i32,
    text_length: i32,
) -> i32 {
    b(is_valid && start >= 0 && end >= start && end <= text_length)
}

/// _configureReplacement separators bitmask: 1 leading, 2 trailing.
/// Dart supplies whether the neighbouring char trims to non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_configure_code(
    start: i32,
    end: i32,
    text_length: i32,
    before_non_empty: bool,
    after_non_empty: bool,
) -> i32 {
    let mut mask = 0;
    if start > 0 && before_non_empty {
        mask |= 1;
    }
    if end < text_length && after_non_empty {
        mask |= 2;
    }
    mask
}

/// Elapsed tick gate.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_tick_code(disposed: bool, listening: bool) -> i32 {
    b(!disposed && listening)
}

/// dispose gate: 1 run teardown.
#[flutter_rust_bridge::frb(sync)]
pub fn vc_dispose_code(disposed: bool) -> i32 {
    b(!disposed)
}

/// Attachment largeProgress: [1, clamped] or [0] null; NaN declines [0]
/// only when Dart would also produce NaN from non-finite inputs, which
/// cannot occur for int received/total, so non-finite declines to Dart
/// via [-1].
#[flutter_rust_bridge::frb(sync)]
pub fn att_progress_plan(
    has_download: bool,
    has_received: bool,
    received: f64,
    has_total: bool,
    total: f64,
) -> Vec<f64> {
    if !received.is_finite() || !total.is_finite() {
        return vec![-1.0];
    }
    if !has_download || !has_received || !has_total || total <= 0.0 {
        return vec![0.0];
    }
    vec![1.0, (received / total).clamp(0.0, 1.0)]
}

/// ensureBytes: 0 inactive, 1 cached, 2 join download, 3 start fetch.
#[flutter_rust_bridge::frb(sync)]
pub fn att_ensure_code(active: bool, has_bytes: bool, has_download: bool) -> i32 {
    if !active {
        0
    } else if has_bytes {
        1
    } else if has_download {
        2
    } else {
        3
    }
}

/// _fetch result: 1 too large feedback, 0 keep bytes. Length as f64.
#[flutter_rust_bridge::frb(sync)]
pub fn att_fetch_result_code(length: f64, max_bytes: f64) -> i32 {
    if !length.is_finite() || !max_bytes.is_finite() {
        return -1;
    }
    b(length > max_bytes)
}

/// Feedback index for fetch/stream errors: downloadedTooLarge=0,
/// overPhoneLimit=1, downloadFailed=2. kind: 0 fetch, 1 stream.
#[flutter_rust_bridge::frb(sync)]
pub fn att_error_feedback_code(kind: i32, is_size_limit: bool) -> i32 {
    if !is_size_limit {
        return 2;
    }
    if kind == 1 {
        1
    } else {
        0
    }
}

/// _shouldStreamLarge.
#[flutter_rust_bridge::frb(sync)]
pub fn att_should_stream_code(
    has_bytes: bool,
    feedback_is_too_large: bool,
    error_is_size_limit: bool,
) -> i32 {
    b(!has_bytes && feedback_is_too_large && error_is_size_limit)
}

/// _ensureLargeFile: 1 cached file, 0 join/start download.
#[flutter_rust_bridge::frb(sync)]
pub fn att_ensure_large_code(has_file: bool) -> i32 {
    b(has_file)
}

/// Progress notify throttle: 1 notify (200ms elapsed).
#[flutter_rust_bridge::frb(sync)]
pub fn att_progress_notify_code(elapsed_ms: f64) -> i32 {
    if !elapsed_ms.is_finite() {
        return -1;
    }
    b(elapsed_ms >= 200.0)
}

/// Stream finish: 1 delete directory and return null.
#[flutter_rust_bridge::frb(sync)]
pub fn att_stream_finish_code(current: bool, has_name: bool) -> i32 {
    b(!current || !has_name)
}

/// save/share action gate.
#[flutter_rust_bridge::frb(sync)]
pub fn att_action_gate_code(active_flag: bool, acting: bool) -> i32 {
    b(active_flag && !acting)
}

/// Save destination feedback: saved=3, saveCancelled=4.
#[flutter_rust_bridge::frb(sync)]
pub fn att_save_feedback_code(has_destination: bool, destination_empty: bool) -> i32 {
    if !has_destination || destination_empty {
        4
    } else {
        3
    }
}

/// _safeFilename: replace / \ and control chars with _, empty/dot names
/// become "attachment".
#[flutter_rust_bridge::frb(sync)]
pub fn att_safe_filename(name: String) -> String {
    let safe: String = name
        .chars()
        .map(|c| {
            if c == '/' || c == '\\' || (c as u32) <= 0x1f {
                '_'
            } else {
                c
            }
        })
        .collect();
    if safe.is_empty() || safe == "." || safe == ".." {
        "attachment".to_string()
    } else {
        safe
    }
}

/// attachmentMimeType: ["1", mime] or ["0"] unmapped.
#[flutter_rust_bridge::frb(sync)]
pub fn att_mime_plan(extension: String) -> Vec<String> {
    let mime = match extension.as_str() {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "bmp" => "image/bmp",
        "tif" | "tiff" => "image/tiff",
        "svg" => "image/svg+xml",
        "pdf" => "application/pdf",
        "json" => "application/json",
        "csv" => "text/csv",
        "md" | "markdown" => "text/markdown",
        "txt" | "log" => "text/plain",
        "html" | "htm" => "text/html",
        "xml" => "application/xml",
        "mp4" | "m4v" => "video/mp4",
        "mov" => "video/quicktime",
        "webm" => "video/webm",
        "mkv" => "video/x-matroska",
        "avi" => "video/x-msvideo",
        "3gp" => "video/3gpp",
        "mp3" => "audio/mpeg",
        "wav" => "audio/wav",
        "ogg" => "audio/ogg",
        "m4a" => "audio/mp4",
        "zip" => "application/zip",
        "docx" => {
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        }
        "xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx" => {
            "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        }
        _ => return vec!["0".to_string()],
    };
    vec!["1".to_string(), mime.to_string()]
}

/// dispose gate: 1 run teardown.
#[flutter_rust_bridge::frb(sync)]
pub fn att_dispose_code(active_flag: bool) -> i32 {
    b(active_flag)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn voice_codes() {
        assert_eq!(vc_clear_paused_code(false, true), 1);
        assert_eq!(vc_start_gate_code(false, false, false), 1);
        assert_eq!(vc_start_gate_code(false, true, false), 0);
        assert_eq!(vc_stop_code(false, false, true, false), 1);
        assert_eq!(vc_stop_code(false, true, false, true), 2);
        assert_eq!(vc_stop_code(false, true, false, false), 3);
        assert_eq!(vc_stop_finish_code(false, 2, 2, false, false, true), 2);
        assert_eq!(vc_empty_result_code(false, true, true, false), 2);
        assert_eq!(vc_range_valid_code(true, true, 1, 3, 5), 1);
        assert_eq!(vc_range_valid_code(true, true, 3, 1, 5), 0);
        assert_eq!(vc_status_code("Listening".into(), false, true, false, false, false), 1);
        assert_eq!(vc_status_code("notListening".into(), false, true, false, false, true), 2);
        assert_eq!(vc_status_code("done".into(), false, true, false, false, true), 4);
        assert_eq!(vc_status_code("döné".into(), false, true, false, false, true), -1);
        assert_eq!(vc_configure_code(2, 3, 9, true, true), 3);
        assert_eq!(vc_configure_code(0, 9, 9, true, true), 0);
        assert_eq!(vc_selection_valid_code(true, 0, 9, 9), 1);
        assert_eq!(vc_deadline_fire_code(false, 1, 1, false, true, true), 1);
    }

    #[test]
    fn attachment_codes() {
        assert_eq!(att_progress_plan(true, true, 50.0, true, 100.0), vec![1.0, 0.5]);
        assert_eq!(att_progress_plan(true, true, 150.0, true, 100.0), vec![1.0, 1.0]);
        assert_eq!(att_progress_plan(false, true, 50.0, true, 100.0), vec![0.0]);
        assert_eq!(att_ensure_code(true, false, true), 2);
        assert_eq!(att_fetch_result_code(26.0, 25.0), 1);
        assert_eq!(att_error_feedback_code(1, true), 1);
        assert_eq!(att_error_feedback_code(0, false), 2);
        assert_eq!(att_should_stream_code(false, true, true), 1);
        assert_eq!(att_progress_notify_code(200.0), 1);
        assert_eq!(att_save_feedback_code(false, false), 4);
        assert_eq!(att_save_feedback_code(true, false), 3);
        assert_eq!(att_safe_filename("a/b\\c\u{1}d".into()), "a_b_c_d");
        assert_eq!(att_safe_filename("..".into()), "attachment");
        assert_eq!(att_safe_filename("".into()), "attachment");
        assert_eq!(att_mime_plan("png".into()), vec!["1", "image/png"]);
        assert_eq!(att_mime_plan("PNG".into()), vec!["0"]);
        assert_eq!(att_mime_plan("xyz".into()), vec!["0"]);
    }
}
