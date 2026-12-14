//! "What's new" pending-release-notes selection plan.
//!
//! Preferences, dialogs and note text stay in Dart; the plan is
//! Rust-only exact, including Dart `int.tryParse` part semantics.

fn dart_whitespace(c: char) -> bool {
    matches!(c, '\u{9}'..='\u{d}' | ' ' | '\u{85}' | '\u{a0}' | '\u{1680}'
        | '\u{2000}'..='\u{200a}' | '\u{2028}' | '\u{2029}' | '\u{202f}'
        | '\u{205f}' | '\u{3000}' | '\u{feff}')
}

/// Dart `int.tryParse(p) ?? 0`: trim, optional sign, decimal or 0x hex,
/// overflow or malformed is 0.
fn parse_dart_int(p: &str) -> i64 {
    let t = p.trim_matches(dart_whitespace);
    let (sign, rest) = if let Some(r) = t.strip_prefix('-') {
        (-1i128, r)
    } else if let Some(r) = t.strip_prefix('+') {
        (1i128, r)
    } else {
        (1i128, t)
    };
    let v = if let Some(hex) = rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X")) {
        i128::from_str_radix(hex, 16).ok()
    } else {
        rest.parse::<i128>().ok()
    };
    v.and_then(|n| i64::try_from(sign * n).ok()).unwrap_or(0)
}

fn parts(version: &str) -> Vec<i64> {
    let head = version.split(['-', '+']).next().unwrap_or("");
    head.split('.').map(parse_dart_int).collect()
}

fn compare(a: &str, b: &str) -> i128 {
    let x = parts(a);
    let y = parts(b);
    for i in 0..x.len().max(y.len()) {
        let d = i128::from(x.get(i).copied().unwrap_or(0))
            - i128::from(y.get(i).copied().unwrap_or(0));
        if d != 0 {
            return d;
        }
    }
    0
}

/// Pending notes as flattened [note index, item count, item indices...]
/// groups, newest first as given. Empty means nothing to show; [-1]
/// is a malformed-input plan error in Dart. Item platform masks are flattened in
/// note order: -1 means every platform, otherwise a bitmask over
/// TargetPlatform.index, tested against target_index.
#[flutter_rust_bridge::frb(sync)]
pub fn whats_new_pending_plan(
    versions: Vec<String>,
    item_counts: Vec<i32>,
    item_platform_masks: Vec<i32>,
    has_saved_connections: bool,
    seen_present: bool,
    seen: String,
    target_index: i32,
) -> Vec<i32> {
    if versions.len() != item_counts.len()
        || item_counts.iter().any(|c| *c < 0)
        || item_counts.iter().map(|c| *c as usize).sum::<usize>() != item_platform_masks.len()
        || !(0..31).contains(&target_index)
    {
        return vec![-1];
    }
    if versions.is_empty() || !has_saved_connections {
        return Vec::new();
    }
    if seen_present && compare(&versions[0], &seen) <= 0 {
        return Vec::new();
    }
    let mut plan = Vec::new();
    let mut offset = 0usize;
    for (note, version) in versions.iter().enumerate() {
        let count = item_counts[note] as usize;
        let masks = &item_platform_masks[offset..offset + count];
        offset += count;
        if seen_present && compare(version, &seen) <= 0 {
            continue;
        }
        let items: Vec<i32> = masks
            .iter()
            .enumerate()
            .filter(|(_, mask)| **mask == -1 || (*mask >> target_index) & 1 == 1)
            .map(|(i, _)| i as i32)
            .collect();
        if items.is_empty() {
            continue;
        }
        plan.push(note as i32);
        plan.push(items.len() as i32);
        plan.extend(items);
    }
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(seen_present: bool, seen: &str, target: i32) -> Vec<i32> {
        // 1.1.0: one all-platform item. 1.0.0: all, android(0), iOS(2).
        whats_new_pending_plan(
            vec!["1.1.0".into(), "1.0.0".into()],
            vec![1, 3],
            vec![-1, -1, 1 << 0, 1 << 2],
            true,
            seen_present,
            seen.into(),
            target,
        )
    }

    #[test]
    fn whats_new_pending_matches_dart() {
        assert_eq!(plan(false, "", 0), vec![0, 1, 0, 1, 2, 0, 1]);
        assert_eq!(plan(false, "", 2), vec![0, 1, 0, 1, 2, 0, 2]);
        assert_eq!(plan(true, "1.0.0", 0), vec![0, 1, 0]);
        assert_eq!(plan(true, "1.1.0", 0), Vec::<i32>::new());
        assert_eq!(plan(true, "2.0", 0), Vec::<i32>::new());
        // Fresh install: no saved connections.
        assert_eq!(
            whats_new_pending_plan(vec!["1.1.0".into()], vec![1], vec![-1], false, false, "".into(), 0),
            Vec::<i32>::new()
        );
        // Non-plain seen parts parse as 0 exactly like Dart int.tryParse.
        assert_eq!(plan(true, "1.0.x", 0), vec![0, 1, 0]);
        assert_eq!(plan(true, " 0x1.0 ", 0), vec![0, 1, 0]);
        assert_eq!(plan(true, "", 0), vec![0, 1, 0, 1, 2, 0, 1]);
        // Ragged input declines.
        assert_eq!(
            whats_new_pending_plan(vec!["1.1.0".into()], vec![2], vec![-1], true, false, "".into(), 0),
            vec![-1]
        );
    }
}
