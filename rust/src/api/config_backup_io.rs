//! Config backup file decisions.
//!
//! Dart keeps file picking, writing, the share sheet, encryption
//! and the original logic as fallback. Only the stamp, stale-file,
//! version and dismissal decisions move.

/// Export stamp exactly as Dart: colons become dashes and
/// everything from the first dot is dropped.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_stamp(iso: String) -> String {
    let dashed = iso.replace(':', "-");
    match dashed.find('.') {
        Some(index) => dashed[..index].to_string(),
        None => dashed,
    }
}

/// Export file name for a stamp.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_file_name(stamp: String) -> String {
    format!("hermes-config-{stamp}.json")
}

/// 1 when a temp-dir entry is a stale export exactly as Dart:
/// path contains the export marker and ends in .json.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_stale_code(path: String) -> i32 {
    if path.contains("/hermes-config-") && path.ends_with(".json") {
        1
    } else {
        0
    }
}

/// App version string, or the Dart unknown fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_app_version(version: String, build: String, ok: bool) -> String {
    if ok {
        format!("{version}+{build}")
    } else {
        "unknown".to_string()
    }
}

/// 1 when the share sheet was dismissed, by status name.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_dismissed_code(status_name: String) -> i32 {
    if status_name == "dismissed" {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_decisions() {
        assert_eq!(
            backup_stamp("2026-12-08T23:42:00.123".into()),
            "2026-12-08T23-42-00"
        );
        assert_eq!(backup_stamp("2026-12-08".into()), "2026-12-08");
        assert_eq!(
            backup_file_name("2026-12-08T23-42-00".into()),
            "hermes-config-2026-12-08T23-42-00.json"
        );
        assert_eq!(backup_stale_code("/tmp/hermes-config-x.json".into()), 1);
        assert_eq!(backup_stale_code("/tmp/hermes-config-x.txt".into()), 0);
        assert_eq!(backup_stale_code("/tmp/other.json".into()), 0);
        assert_eq!(
            backup_app_version("1.1.0".into(), "7".into(), true),
            "1.1.0+7"
        );
        assert_eq!(backup_app_version("".into(), "".into(), false), "unknown");
        assert_eq!(backup_dismissed_code("dismissed".into()), 1);
        assert_eq!(backup_dismissed_code("success".into()), 0);
    }
}
