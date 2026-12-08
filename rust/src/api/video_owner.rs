//! Attachment video directory-owner name and marker plans.
//!
//! Files, locks and Dart originals stay in Dart. Only the pure
//! name parse and marker comparison move.

/// Dart regex name parse for video owner directories.
/// Returns the pid digits, empty when the name does not match,
/// or "-1" to decline non-ASCII names to Dart. A pid that
/// overflows Dart int parsing also returns empty, matching
/// `int.tryParse` returning null there.
#[flutter_rust_bridge::frb(sync)]
pub fn video_owner_pid_plan(name: String) -> String {
    if !name.is_ascii() {
        return "-1".to_string();
    }
    let Some(rest) = name.strip_prefix("hermes-video-v1-") else {
        return String::new();
    };
    let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
    if digits.is_empty()
        || digits.starts_with('0')
        || !rest[digits.len()..].starts_with('-')
        || digits.parse::<i64>().is_err()
    {
        return String::new();
    }
    digits
}

/// 1 when marker contents exactly match the owner pid line.
#[flutter_rust_bridge::frb(sync)]
pub fn video_marker_ok_code(contents: String, owner_pid: String) -> i32 {
    i32::from(contents == format!("hermes-video-v1:{owner_pid}\n"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn owner_name_matches_dart_regex() {
        assert_eq!(video_owner_pid_plan("hermes-video-v1-123-abc".into()), "123");
        assert_eq!(video_owner_pid_plan("hermes-video-v1-0-abc".into()), "");
        assert_eq!(video_owner_pid_plan("hermes-video-v1-012-abc".into()), "");
        assert_eq!(video_owner_pid_plan("hermes-video-v1-123".into()), "");
        assert_eq!(video_owner_pid_plan("other-123-abc".into()), "");
        assert_eq!(
            video_owner_pid_plan("hermes-video-v1-99999999999999999999-x".into()),
            ""
        );
        assert_eq!(video_owner_pid_plan("hermes-video-v1-12é-x".into()), "-1");
        assert_eq!(
            video_marker_ok_code("hermes-video-v1:123\n".into(), "123".into()),
            1
        );
        assert_eq!(
            video_marker_ok_code("hermes-video-v1:124\n".into(), "123".into()),
            0
        );
    }
}
