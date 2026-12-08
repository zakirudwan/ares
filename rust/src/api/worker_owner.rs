//! Workspace worker, scoped profile owner and attachment draft decisions.
//! Dart keeps RPC, socket binding, seen-set mutation, objects and the
//! original implementations as fallback. Non-ASCII input declines wherever
//! Dart trim could differ.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, ' ' | '\t' | '\n' | '\r' | '\u{b}' | '\u{c}'))
}

/// 1 steerable, 0 not. Accepting follows the Dart tri-state: -1 null,
/// 0 false, 1 true; only true with running or queued can steer.
#[flutter_rust_bridge::frb(sync)]
pub fn worker_can_steer_code(accepting: i32, status: String) -> i32 {
    i32::from(accepting == 1 && matches!(status.as_str(), "running" | "queued"))
}

/// 1 valid id, 0 invalid, -1 decline non-ASCII so Dart trim stays exact.
/// The seen set itself stays in Dart; only its membership is passed in.
#[flutter_rust_bridge::frb(sync)]
pub fn worker_id_code(id: String, seen_contains: bool) -> i32 {
    if !id.is_ascii() {
        return -1;
    }
    let valid = !id.is_empty()
        && trim_ascii(&id) == id
        && !id.bytes().any(|b| b < 0x20 || b == 0x7f)
        && !seen_contains;
    i32::from(valid)
}

/// 1 both roster counts are non-negative ints, 0 invalid. Values arrive as
/// f64 only for their sign; the int type check itself is passed in.
#[flutter_rust_bridge::frb(sync)]
pub fn worker_counts_code(
    children_is_int: bool,
    children: f64,
    background_is_int: bool,
    background: f64,
) -> i32 {
    i32::from(
        children_is_int && children >= 0.0 && background_is_int && background >= 0.0,
    )
}

/// Steer text plan: ["-1"] decline, ["0"] empty after trim, ["1", text].
#[flutter_rust_bridge::frb(sync)]
pub fn worker_steer_text_plan(text: String) -> Vec<String> {
    if !text.is_ascii() {
        return vec!["-1".into()];
    }
    let trimmed = trim_ascii(&text);
    if trimmed.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), trimmed.into()]
    }
}

/// Receipt code in WorkerSteerReceipt order: 0 queued, 1 rejected,
/// 2 anything else (Dart fails invalid).
#[flutter_rust_bridge::frb(sync)]
pub fn worker_steer_receipt_code(status: String) -> i32 {
    match status.as_str() {
        "queued" => 0,
        "rejected" => 1,
        _ => 2,
    }
}

/// 1 the bound target is current and on the requested profile, 0 mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn profile_owner_match_code(
    is_current: bool,
    has_effective: bool,
    effective: String,
    profile: String,
) -> i32 {
    i32::from(is_current && has_effective && effective == profile)
}

/// 1 image kind, 0 other. Kind index follows AttachmentDraftKind order
/// (image, genericFile).
#[flutter_rust_bridge::frb(sync)]
pub fn attachment_is_image_code(kind_index: i32) -> i32 {
    i32::from(kind_index == 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn worker_decisions() {
        assert_eq!(worker_can_steer_code(1, "running".into()), 1);
        assert_eq!(worker_can_steer_code(1, "queued".into()), 1);
        assert_eq!(worker_can_steer_code(-1, "running".into()), 0);
        assert_eq!(worker_can_steer_code(0, "running".into()), 0);
        assert_eq!(worker_can_steer_code(1, "done".into()), 0);
        assert_eq!(worker_id_code("w-1".into(), false), 1);
        assert_eq!(worker_id_code("".into(), false), 0);
        assert_eq!(worker_id_code(" w".into(), false), 0);
        assert_eq!(worker_id_code("w\t".into(), false), 0);
        assert_eq!(worker_id_code("w\u{7f}".into(), false), 0);
        assert_eq!(worker_id_code("w".into(), true), 0);
        assert_eq!(worker_id_code("wé".into(), false), -1);
        assert_eq!(worker_counts_code(true, 2.0, true, 0.0), 1);
        assert_eq!(worker_counts_code(true, -1.0, true, 0.0), 0);
        assert_eq!(worker_counts_code(false, 2.0, true, 0.0), 0);
        assert_eq!(worker_counts_code(true, 2.0, true, -0.5), 0);
        assert_eq!(worker_steer_text_plan("  go  ".into()), ["1", "go"]);
        assert_eq!(worker_steer_text_plan(" \t ".into()), ["0"]);
        assert_eq!(worker_steer_text_plan("é".into()), ["-1"]);
        assert_eq!(worker_steer_receipt_code("queued".into()), 0);
        assert_eq!(worker_steer_receipt_code("rejected".into()), 1);
        assert_eq!(worker_steer_receipt_code("other".into()), 2);
    }

    #[test]
    fn owner_and_attachment_decisions() {
        assert_eq!(
            profile_owner_match_code(true, true, "p".into(), "p".into()),
            1
        );
        assert_eq!(
            profile_owner_match_code(false, true, "p".into(), "p".into()),
            0
        );
        assert_eq!(
            profile_owner_match_code(true, false, "".into(), "p".into()),
            0
        );
        assert_eq!(
            profile_owner_match_code(true, true, "q".into(), "p".into()),
            0
        );
        assert_eq!(attachment_is_image_code(0), 1);
        assert_eq!(attachment_is_image_code(1), 0);
    }
}
