//! Transcript export routing plans.
//!
//! Dart keeps the file picker, share sheet, cache file and the
//! original routing as fallback. Only the platform/format
//! decisions move.

/// Export plan as `[route, mime_code]`: route 0 desktop save
/// dialog (picker writes bytes), 1 Linux save dialog (Dart
/// writes the chosen path), 2 mobile cache file plus share
/// sheet, -1 unknown platform (Dart fallback). Mime code
/// 0 json, 1 md, 2 html, -1 unknown format (no mime type).
/// Platform is the Dart `TargetPlatform.index`: android 0,
/// fuchsia 1, iOS 2, linux 3, macOS 4, windows 5.
#[flutter_rust_bridge::frb(sync)]
pub fn transcript_export_plan(platform_index: i32, format: String) -> Vec<i32> {
    let route = match platform_index {
        0 | 2 => 2,
        3 => 1,
        1 | 4 | 5 => 0,
        _ => -1,
    };
    let mime = match format.as_str() {
        "json" => 0,
        "md" => 1,
        "html" => 2,
        _ => -1,
    };
    vec![route, mime]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn transcript_export_plan_matches_dart() {
        assert_eq!(transcript_export_plan(0, "json".into()), vec![2, 0]);
        assert_eq!(transcript_export_plan(2, "md".into()), vec![2, 1]);
        assert_eq!(transcript_export_plan(3, "html".into()), vec![1, 2]);
        assert_eq!(transcript_export_plan(4, "json".into()), vec![0, 0]);
        assert_eq!(transcript_export_plan(5, "txt".into()), vec![0, -1]);
        assert_eq!(transcript_export_plan(1, "md".into()), vec![0, 1]);
        assert_eq!(transcript_export_plan(99, "json".into()), vec![-1, 0]);
        assert_eq!(transcript_export_plan(0, "JSON".into()), vec![2, -1]);
    }
}
