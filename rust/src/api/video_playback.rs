//! Video playback memory plans.
//!
//! Dart keeps the per-chat maps and the original logic as
//! fallback. Only speed validation, start-speed choice and
//! eviction counts move.

/// Dart `isVideoPlaybackSpeed`: finite, 0.25 to 4 inclusive.
#[flutter_rust_bridge::frb(sync)]
pub fn video_speed_ok(speed: f64) -> bool {
    speed.is_finite() && (0.25..=4.0).contains(&speed)
}

/// Start speed: the source speed when present, else the chat
/// speed when present, else 1. Presence flags keep a stored
/// NaN distinguishable from absent, matching Dart null checks.
#[flutter_rust_bridge::frb(sync)]
pub fn video_start_speed(
    has_source: bool,
    source_speed: f64,
    has_chat: bool,
    chat_speed: f64,
) -> f64 {
    if has_source {
        source_speed
    } else if has_chat {
        chat_speed
    } else {
        1.0
    }
}

/// Eviction counts after an insert: sources beyond 24 per
/// chat and chats beyond 32, oldest first in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn video_evict_counts(sources: i32, chats: i32) -> Vec<i32> {
    vec![(sources - 24).max(0), (chats - 32).max(0)]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn video_playback_matches_dart() {
        assert!(video_speed_ok(0.25));
        assert!(video_speed_ok(4.0));
        assert!(!video_speed_ok(0.24));
        assert!(!video_speed_ok(f64::NAN));
        assert!(!video_speed_ok(f64::INFINITY));
        assert_eq!(video_start_speed(true, 1.5, true, 2.0), 1.5);
        assert_eq!(video_start_speed(false, 0.0, true, 2.0), 2.0);
        assert_eq!(video_start_speed(false, 0.0, false, 0.0), 1.0);
        assert_eq!(video_evict_counts(24, 32), vec![0, 0]);
        assert_eq!(video_evict_counts(27, 40), vec![3, 8]);
    }
}
