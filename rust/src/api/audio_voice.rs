//! Attachment-audio session and Windows voice-tool decisions. Dart keeps
//! players, files, processes, objects and originals as fallback.

const MAX_VOICE_BYTES: f64 = 6.0 * 1024.0 * 1024.0;
const MAX_VOICE_MS: f64 = 600.0 * 1000.0;

fn exact(v: f64) -> bool {
    v.is_finite() && v.abs() <= 9_007_199_254_740_992.0
}

/// 1 when the chunk fits the bound, 0 when it exceeds, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_chunk_code(current: f64, chunk: f64, max: f64) -> i32 {
    if !exact(current) || !exact(chunk) || !exact(max) || current < 0.0 || chunk < 0.0 {
        return -1;
    }
    i32::from(current + chunk <= max)
}

/// 0 closed (return false), 1 unsupported container, 2 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_open_code(closed: bool, is_audio: bool) -> i32 {
    if closed {
        0
    } else if is_audio {
        2
    } else {
        1
    }
}

/// 0 closed (return false), 1 unavailable, 2 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_data_code(closed: bool, has_data: bool) -> i32 {
    if closed {
        0
    } else if has_data {
        2
    } else {
        1
    }
}

/// 0 no-op, 1 set allowed only, 2 set, bump epoch and pause.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_allowed_code(closed: bool, allowed: bool, current: bool) -> i32 {
    if closed || allowed == current {
        0
    } else if allowed {
        1
    } else {
        2
    }
}

/// 1 when play may proceed at entry.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_play_gate_code(closed: bool, allowed: bool) -> i32 {
    i32::from(!closed && allowed)
}

/// 1 when this session may still play.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_can_play_code(closed: bool, allowed: bool, epoch_eq: bool, intent_eq: bool) -> i32 {
    i32::from(!closed && allowed && epoch_eq && intent_eq)
}

/// 0 no previous owner, 1 close it, 2 pause it then close if it closed.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_previous_code(has_prev: bool, identical: bool, prev_closed: bool) -> i32 {
    if !has_prev || identical {
        0
    } else if prev_closed {
        1
    } else {
        2
    }
}

/// 1 when a command may be enqueued.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_enqueue_code(closed: bool, has_player: bool) -> i32 {
    i32::from(!closed && has_player)
}

/// Executable file name for the platform.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_tool_name(base: String, is_windows: bool) -> String {
    if is_windows {
        format!("{base}.exe")
    } else {
        base
    }
}

/// 1 use the explicit executable, 0 look beside the app.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_resolve_code(has_explicit: bool) -> i32 {
    i32::from(has_explicit)
}

/// 1 owned voice fragment, 0 not owned, -1 decline non-ASCII path so Dart
/// Unicode lowercasing stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_owned_code(parent_match: bool, path: String, length: f64) -> i32 {
    if !path.is_ascii() || !exact(length) {
        return -1;
    }
    let lower = path.to_ascii_lowercase();
    i32::from(parent_match && lower.ends_with(".m4a") && (1.0..=MAX_VOICE_BYTES).contains(&length))
}

/// [milliseconds] rounded half away from zero like Dart, [] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_duration_plan(seconds: f64) -> Vec<f64> {
    if !exact(seconds) || (seconds * 1000.0).abs() > 9_007_199_254_740_992.0 {
        return Vec::new();
    }
    vec![(seconds * 1000.0).round()]
}

/// 1 when a join may proceed past the count/directory gate.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_join_gate_code(count: i32, all_same_dir: bool) -> i32 {
    i32::from(count >= 2 && all_same_dir)
}

/// 1 when the total duration is within bounds, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_total_code(total_ms: f64) -> i32 {
    if !exact(total_ms) {
        return -1;
    }
    i32::from(total_ms <= MAX_VOICE_MS)
}

/// ffmpeg concat filter graph for `count` audio inputs.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_concat_filter(count: i32) -> String {
    let mut labels = String::new();
    for i in 0..count.max(0) {
        labels.push_str(&format!("[{i}:a]"));
    }
    format!("{labels}concat=n={count}:v=0:a=1[out]")
}

/// 1 when the joined output exists and is non-empty, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn voice_output_code(exists: bool, length: f64) -> i32 {
    if !exact(length) {
        return -1;
    }
    i32::from(exists && length > 0.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn audio_decisions() {
        assert_eq!(audio_chunk_code(10.0, 5.0, 15.0), 1);
        assert_eq!(audio_chunk_code(10.0, 6.0, 15.0), 0);
        assert_eq!(audio_chunk_code(f64::NAN, 1.0, 15.0), -1);
        assert_eq!(audio_open_code(true, false), 0);
        assert_eq!(audio_open_code(false, false), 1);
        assert_eq!(audio_open_code(false, true), 2);
        assert_eq!(audio_data_code(false, false), 1);
        assert_eq!(audio_allowed_code(false, true, true), 0);
        assert_eq!(audio_allowed_code(false, true, false), 1);
        assert_eq!(audio_allowed_code(false, false, true), 2);
        assert_eq!(audio_can_play_code(false, true, true, false), 0);
        assert_eq!(audio_previous_code(true, false, true), 1);
        assert_eq!(audio_previous_code(true, false, false), 2);
        assert_eq!(audio_enqueue_code(false, false), 0);
    }

    #[test]
    fn voice_decisions() {
        assert_eq!(voice_tool_name("ffmpeg".into(), true), "ffmpeg.exe");
        assert_eq!(voice_tool_name("ffmpeg".into(), false), "ffmpeg");
        assert_eq!(voice_owned_code(true, "/x/A.M4A".into(), 10.0), 1);
        assert_eq!(voice_owned_code(true, "/x/a.mp3".into(), 10.0), 0);
        assert_eq!(voice_owned_code(true, "/x/é.m4a".into(), 10.0), -1);
        assert_eq!(voice_owned_code(true, "/x/a.m4a".into(), 0.0), 0);
        assert_eq!(voice_duration_plan(1.2345), vec![1235.0]);
        assert_eq!(voice_duration_plan(-0.0015), vec![-2.0]);
        assert!(voice_duration_plan(f64::INFINITY).is_empty());
        assert_eq!(voice_join_gate_code(1, true), 0);
        assert_eq!(voice_total_code(600_000.0), 1);
        assert_eq!(voice_total_code(600_001.0), 0);
        assert_eq!(
            voice_concat_filter(2),
            "[0:a][1:a]concat=n=2:v=0:a=1[out]"
        );
        assert_eq!(voice_output_code(true, 1.0), 1);
        assert_eq!(voice_output_code(true, 0.0), 0);
    }
}
