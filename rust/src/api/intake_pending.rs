//! Composer intake classification and normal-gateway pending receipt
//! decisions. Dart keeps the queue, file existence checks, SharedPreferences,
//! JSON maps and the original implementations as fallback. Non-ASCII input
//! declines wherever Dart trim, lowercase or UTF-16 indices could differ.

fn ascii(s: &str) -> bool {
    s.is_ascii()
}

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, ' ' | '\t' | '\n' | '\r' | '\u{b}' | '\u{c}'))
}

/// 1 image extension, 0 not, -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_image_code(path: String) -> i32 {
    if !ascii(&path) {
        return -1;
    }
    let Some(dot) = path.rfind('.') else {
        return 0;
    };
    if dot == path.len() - 1 {
        return 0;
    }
    let ext = path[dot + 1..].to_ascii_lowercase();
    i32::from(matches!(ext.as_str(), "png" | "jpg" | "jpeg" | "webp"))
}

/// Clipboard path plan: ["-1"] decline, ["0"] none, ["1", path].
#[flutter_rust_bridge::frb(sync)]
pub fn intake_clipboard_path_plan(text: String) -> Vec<String> {
    if !ascii(&text) {
        return vec!["-1".into()];
    }
    let trimmed = trim_ascii(&text);
    if trimmed.is_empty() || trimmed.contains('\n') || trimmed.contains('\r') {
        return vec!["0".into()];
    }
    if trimmed.starts_with("file://") {
        // Uri parsing and toFilePath stay with Dart.
        return vec!["-1".into()];
    }
    let b = trimmed.as_bytes();
    let windows = b.len() >= 3
        && b[0].is_ascii_alphabetic()
        && b[1] == b':'
        && (b[2] == b'\\' || b[2] == b'/');
    if trimmed.starts_with('/') || windows {
        vec!["1".into(), trimmed.into()]
    } else {
        vec!["0".into()]
    }
}

/// Drag plan [kind, directory flag], kind follows LocalIntake order
/// (leaveText, pastedText, imageFile, genericFile, reference); [-1] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn intake_drag_plan(on_gateway: bool, directory: bool, path: String) -> Vec<i32> {
    if on_gateway || directory {
        return vec![4, i32::from(directory)];
    }
    match intake_image_code(path) {
        -1 => vec![-1],
        1 => vec![2, 0],
        _ => vec![3, 0],
    }
}

/// Paste plan: ["-1"] decline, ["kind"] or ["kind", path].
#[flutter_rust_bridge::frb(sync)]
pub fn intake_paste_plan(
    inserted: String,
    threshold: i32,
    path_exists: bool,
    directory: bool,
) -> Vec<String> {
    if !ascii(&inserted) || threshold < 0 {
        return vec!["-1".into()];
    }
    if inserted.len() as i64 > threshold as i64 {
        return vec!["1".into(), inserted];
    }
    let plan = intake_clipboard_path_plan(inserted);
    match plan.first().map(String::as_str) {
        Some("-1") => vec!["-1".into()],
        Some("1") => {
            let path = plan[1].clone();
            if !path_exists {
                vec!["0".into()]
            } else if directory {
                vec!["4".into(), path]
            } else if intake_image_code(path.clone()) == 1 {
                vec!["2".into(), path]
            } else {
                vec!["3".into(), path]
            }
        }
        _ => vec!["0".into()],
    }
}

/// PastedChunk.offsetIn; -2 decline non-ASCII, -1 gone.
#[flutter_rust_bridge::frb(sync)]
pub fn pasted_chunk_offset(text: String, chunk: String, caret: i32) -> i32 {
    if !ascii(&text) || !ascii(&chunk) {
        return -2;
    }
    let caret = caret as i64;
    let end = caret + chunk.len() as i64;
    if caret >= 0
        && end <= text.len() as i64
        && &text[caret as usize..end as usize] == chunk.as_str()
    {
        return caret as i32;
    }
    let mut best: i64 = -1;
    if chunk.is_empty() {
        // Dart indexOf('') walks every position; nearest to caret wins,
        // ties keep the earlier position.
        for at in 0..=text.len() as i64 {
            if best < 0 || (at - caret).abs() < (best - caret).abs() {
                best = at;
            }
        }
        return best as i32;
    }
    let mut from = 0usize;
    while let Some(rel) = text[from..].find(&chunk) {
        let at = (from + rel) as i64;
        if best < 0 || (at - caret).abs() < (best - caret).abs() {
            best = at;
        }
        from += rel + 1;
    }
    best as i32
}

/// PastedChunk.detect plan: ["-1"] decline, ["0"] none,
/// ["1", inserted, withoutPaste, caret].
#[flutter_rust_bridge::frb(sync)]
pub fn pasted_chunk_detect_plan(
    before: String,
    start: i32,
    end: i32,
    after: String,
) -> Vec<String> {
    if !ascii(&before) || !ascii(&after) {
        return vec!["-1".into()];
    }
    let (start, end) = (start as i64, end as i64);
    if start < 0 || end < start || end > before.len() as i64 {
        return vec!["0".into()];
    }
    let prefix = &before[..start as usize];
    let suffix = &before[end as usize..];
    if !after.starts_with(prefix) || !after.ends_with(suffix) {
        return vec!["0".into()];
    }
    let length = after.len() as i64 - prefix.len() as i64 - suffix.len() as i64;
    if length < 2 {
        return vec!["0".into()];
    }
    let inserted = &after[prefix.len()..prefix.len() + length as usize];
    vec![
        "1".into(),
        inserted.into(),
        format!("{prefix}{suffix}"),
        prefix.len().to_string(),
    ]
}

/// Pending marker validation: -1 decline non-ASCII id, 0 invalid, 1 valid.
/// floor_kind: 0 null, 1 int, 2 other. Empty strings stand for non-strings.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn pending_marker_code(
    scope: String,
    local_id: String,
    stored_id: String,
    turn_id: String,
    phase: String,
    floor_kind: i32,
    floor_value: f64,
    created_is_int: bool,
    updated_is_int: bool,
) -> i32 {
    let ids = [&scope, &local_id, &stored_id, &turn_id];
    if ids.iter().any(|id| !ascii(id)) {
        return -1;
    }
    let id_ok = |id: &str| !id.is_empty() && id.len() <= 512;
    let floor_ok = match floor_kind {
        0 => true,
        1 => floor_value >= 0.0,
        _ => false,
    };
    let ok = ids.iter().all(|id| id_ok(id))
        && matches!(phase.as_str(), "write_ahead" | "emitted" | "settled")
        && floor_ok
        && created_is_int
        && updated_is_int;
    i32::from(ok)
}

/// Indices load() keeps; [-1] ragged decline.
#[flutter_rust_bridge::frb(sync)]
pub fn pending_load_indices(
    scopes: Vec<String>,
    phases: Vec<String>,
    scope: String,
) -> Vec<i32> {
    if scopes.len() != phases.len() {
        return vec![-1];
    }
    scopes
        .iter()
        .zip(&phases)
        .enumerate()
        .filter(|(_, (s, p))| *s == &scope && p.as_str() != "settled")
        .map(|(i, _)| i as i32)
        .collect()
}

/// Indices put() keeps before appending; [-1] ragged, [-2] capacity reached.
#[flutter_rust_bridge::frb(sync)]
pub fn pending_put_plan(
    keys: Vec<String>,
    phases: Vec<String>,
    new_key: String,
    max_markers: i32,
) -> Vec<i32> {
    if keys.len() != phases.len() || max_markers < 0 {
        return vec![-1];
    }
    let keep: Vec<i32> = keys
        .iter()
        .zip(&phases)
        .enumerate()
        .filter(|(_, (k, p))| *k != &new_key && p.as_str() != "settled")
        .map(|(i, _)| i as i32)
        .collect();
    if keep.len() as i64 >= max_markers as i64 {
        return vec![-2];
    }
    keep
}

/// Indices remove() keeps.
#[flutter_rust_bridge::frb(sync)]
pub fn pending_remove_indices(keys: Vec<String>, key: String) -> Vec<i32> {
    keys.iter()
        .enumerate()
        .filter(|(_, k)| *k != &key)
        .map(|(i, _)| i as i32)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn intake_decisions() {
        assert_eq!(intake_image_code("a.PNG".into()), 1);
        assert_eq!(intake_image_code("a.tar.gz".into()), 0);
        assert_eq!(intake_image_code("a.".into()), 0);
        assert_eq!(intake_image_code("noext".into()), 0);
        assert_eq!(intake_image_code("caf\u{e9}.png".into()), -1);
        assert_eq!(
            intake_clipboard_path_plan("  /tmp/x.png ".into()),
            ["1", "/tmp/x.png"]
        );
        assert_eq!(
            intake_clipboard_path_plan(r"C:\pics\x.jpg".into()),
            ["1", r"C:\pics\x.jpg"]
        );
        assert_eq!(intake_clipboard_path_plan("relative/x".into()), ["0"]);
        assert_eq!(intake_clipboard_path_plan("/a\n/b".into()), ["0"]);
        assert_eq!(
            intake_clipboard_path_plan("file:///tmp/x".into()),
            ["-1"]
        );
        assert_eq!(intake_drag_plan(true, false, "/x.txt".into()), [4, 0]);
        assert_eq!(intake_drag_plan(false, true, "/x.png".into()), [4, 1]);
        assert_eq!(intake_drag_plan(false, false, "/x.webp".into()), [2, 0]);
        assert_eq!(intake_drag_plan(false, false, "/x.md".into()), [3, 0]);
        assert_eq!(
            intake_paste_plan("abcd".into(), 3, false, false),
            ["1", "abcd"]
        );
        assert_eq!(
            intake_paste_plan("/x.png".into(), 3000, true, false),
            ["2", "/x.png"]
        );
        assert_eq!(
            intake_paste_plan("/x.png".into(), 3000, false, false),
            ["0"]
        );
        assert_eq!(
            intake_paste_plan("/dir".into(), 3000, true, true),
            ["4", "/dir"]
        );
        assert_eq!(intake_paste_plan("hello".into(), 3000, true, false), ["0"]);
    }

    #[test]
    fn pasted_chunk_decisions() {
        assert_eq!(pasted_chunk_offset("abXYcd".into(), "XY".into(), 2), 2);
        // Nearest copy to the caret, earlier copy is not first choice.
        assert_eq!(pasted_chunk_offset("XYabXY".into(), "XY".into(), 4), 4);
        assert_eq!(pasted_chunk_offset("XYabXY".into(), "XY".into(), 3), 4);
        assert_eq!(pasted_chunk_offset("abc".into(), "zz".into(), 1), -1);
        assert_eq!(
            pasted_chunk_detect_plan("abcd".into(), 2, 2, "abXYcd".into()),
            ["1", "XY", "abcd", "2"]
        );
        assert_eq!(
            pasted_chunk_detect_plan("abcd".into(), 2, 3, "abXYd".into()),
            ["1", "XY", "abd", "2"]
        );
        // One-character typing is ignored.
        assert_eq!(
            pasted_chunk_detect_plan("abcd".into(), 2, 2, "abXcd".into()),
            ["0"]
        );
        assert_eq!(
            pasted_chunk_detect_plan("abcd".into(), 9, 9, "abcd".into()),
            ["0"]
        );
    }

    #[test]
    fn pending_decisions() {
        let ok = |phase: &str, kind: i32, value: f64| {
            pending_marker_code(
                "s".into(),
                "l".into(),
                "st".into(),
                "t".into(),
                phase.into(),
                kind,
                value,
                true,
                true,
            )
        };
        assert_eq!(ok("write_ahead", 0, 0.0), 1);
        assert_eq!(ok("settled", 1, 0.0), 1);
        assert_eq!(ok("bogus", 0, 0.0), 0);
        assert_eq!(ok("emitted", 1, -1.0), 0);
        assert_eq!(ok("emitted", 2, 0.0), 0);
        assert_eq!(
            pending_load_indices(
                vec!["a".into(), "a".into(), "b".into()],
                vec!["emitted".into(), "settled".into(), "emitted".into()],
                "a".into(),
            ),
            [0]
        );
        assert_eq!(
            pending_put_plan(
                vec!["k1".into(), "k2".into(), "k3".into()],
                vec!["emitted".into(), "settled".into(), "emitted".into()],
                "k1".into(),
                256,
            ),
            [2]
        );
        assert_eq!(
            pending_put_plan(vec!["k1".into()], vec!["emitted".into()], "k2".into(), 1),
            [-2]
        );
        assert_eq!(
            pending_remove_indices(vec!["k1".into(), "k2".into()], "k1".into()),
            [1]
        );
    }
}
