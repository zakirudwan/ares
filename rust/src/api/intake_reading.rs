//! OS composer intake and transcript-reading decisions. Dart keeps
//! platform channels, files, widgets, objects and originals as fallback.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
}

/// Desktop intake: not web and platform linux(3)/macOS(4)/windows(5) in
/// TargetPlatform order.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_desktop_code(is_web: bool, platform_index: i32) -> i32 {
    i32::from(!is_web && matches!(platform_index, 3..=5))
}

/// Last non-empty path segment split on slash/backslash. Empty vec
/// declines (Dart original throws the same StateError on all-separator
/// paths); otherwise [name].
#[flutter_rust_bridge::frb(sync)]
pub fn intake_file_name_plan(path: String) -> Vec<String> {
    match path.split(['\\', '/']).rfind(|part| !part.is_empty()) {
        Some(name) => vec![name.to_string()],
        None => Vec::new(),
    }
}

/// Clipboard paths whose trim is non-empty, originals kept. A leading
/// "-1" declines when a path edge is non-ASCII (Dart Unicode trim stays
/// exact); a kept path can never be exactly "-1" after that check only
/// when it is the sole element, so decline is ["-1"] and Dart also
/// declines a sole kept "-1" to the original.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_usable_paths(paths: Vec<String>) -> Vec<String> {
    for path in &paths {
        let edge_non_ascii = path
            .chars()
            .next()
            .is_some_and(|c| !c.is_ascii())
            || path.chars().last().is_some_and(|c| !c.is_ascii());
        if edge_non_ascii {
            return vec!["-1".to_string()];
        }
    }
    paths
        .into_iter()
        .filter(|path| !trim_ascii(path).is_empty())
        .collect()
}

/// Staged paste extension for a mime type; anything else is png.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_image_extension(has_mime: bool, mime: String) -> String {
    if !has_mime {
        return "png".to_string();
    }
    match mime.as_str() {
        "image/jpeg" => "jpg",
        "image/webp" => "webp",
        "image/gif" => "gif",
        _ => "png",
    }
    .to_string()
}

/// Clipboard result: 0 null, 1 files win, 2 image as-is, 3 image needs
/// Windows normalization.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_clipboard_code(
    usable_files: bool,
    image_nonempty: bool,
    is_windows: bool,
) -> i32 {
    if usable_files {
        1
    } else if !image_nonempty {
        0
    } else if is_windows {
        3
    } else {
        2
    }
}

/// Bookmark access gate: bookmark present, non-empty, macOS(4).
#[flutter_rust_bridge::frb(sync)]
pub fn intake_bookmark_code(
    has_bookmark: bool,
    bookmark_nonempty: bool,
    platform_index: i32,
) -> i32 {
    i32::from(has_bookmark && bookmark_nonempty && platform_index == 4)
}

/// User bubble fill: 0 keep color, 1 apply opacity alpha. NaN opacity
/// compares false in Dart, so it applies.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_bubble_code(has_opacity: bool, opacity: f64) -> i32 {
    i32::from(has_opacity && !(opacity >= 1.0))
}

/// Reaction store eviction after insert: 1 evict oldest.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_reaction_evict_code(chats: i32, max_chats: i32) -> i32 {
    i32::from(chats > max_chats)
}

/// Reaction tap: 0 clear local, 1 set local, 2 remove saved, 3 set saved.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_reaction_tap_code(has_saved: bool, selected_same: bool) -> i32 {
    match (has_saved, selected_same) {
        (false, true) => 0,
        (false, false) => 1,
        (true, true) => 2,
        (true, false) => 3,
    }
}

/// Celebration sync: 0 reset clock, 1 leave (animations disabled or
/// already running/mid-value), 2 start forward.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_celebration_code(
    play: bool,
    pref_enabled: bool,
    disable_animations: bool,
    animating: bool,
    value: f64,
) -> i32 {
    if !(play && pref_enabled) {
        return 0;
    }
    if disable_animations || animating || value != 0.0 {
        return 1;
    }
    2
}

/// Celebration heart size for clock value.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_heart_size(value: f64) -> f64 {
    16.0 + 8.0 * (1.0 - value)
}

/// Celebration heart alpha for clock value.
#[flutter_rust_bridge::frb(sync)]
pub fn reading_heart_alpha(value: f64) -> f64 {
    1.0 - value
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn intake_decisions() {
        assert_eq!(intake_desktop_code(false, 3), 1);
        assert_eq!(intake_desktop_code(true, 4), 0);
        assert_eq!(intake_desktop_code(false, 0), 0);
        assert_eq!(intake_file_name_plan("a/b\\c.txt".into()), vec!["c.txt"]);
        assert_eq!(intake_file_name_plan("/a/".into()), vec!["a"]);
        assert!(intake_file_name_plan("///".into()).is_empty());
        assert_eq!(
            intake_usable_paths(vec![" a ".into(), "  ".into(), "b".into()]),
            vec![" a ", "b"]
        );
        assert_eq!(intake_usable_paths(vec!["\u{a0}x".into()]), vec!["-1"]);
        assert_eq!(intake_image_extension(true, "image/jpeg".into()), "jpg");
        assert_eq!(intake_image_extension(false, String::new()), "png");
        assert_eq!(intake_clipboard_code(true, true, true), 1);
        assert_eq!(intake_clipboard_code(false, true, true), 3);
        assert_eq!(intake_clipboard_code(false, false, false), 0);
        assert_eq!(intake_bookmark_code(true, true, 4), 1);
        assert_eq!(intake_bookmark_code(true, true, 3), 0);
    }

    #[test]
    fn reading_decisions() {
        assert_eq!(reading_bubble_code(true, 0.8), 1);
        assert_eq!(reading_bubble_code(true, 1.0), 0);
        assert_eq!(reading_bubble_code(true, f64::NAN), 1);
        assert_eq!(reading_bubble_code(false, 0.5), 0);
        assert_eq!(reading_reaction_evict_code(65, 64), 1);
        assert_eq!(reading_reaction_evict_code(64, 64), 0);
        assert_eq!(reading_reaction_tap_code(true, true), 2);
        assert_eq!(reading_reaction_tap_code(false, false), 1);
        assert_eq!(reading_celebration_code(true, true, false, false, 0.0), 2);
        assert_eq!(reading_celebration_code(true, false, false, false, 0.0), 0);
        assert_eq!(reading_celebration_code(true, true, true, false, 0.0), 1);
        assert_eq!(reading_heart_size(0.0), 24.0);
        assert_eq!(reading_heart_alpha(0.25), 0.75);
    }
}
