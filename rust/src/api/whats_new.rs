//! "What's new" pending-release-notes selection plan.
//!
//! Preferences, dialogs, note text and the Dart original stay in Dart.

/// Dotted-numeric version parts, or None to decline: anything after a
/// '-' or '+' is ignored, and a part that is not plain digits declines
/// so Dart keeps its int.tryParse semantics.
fn parts(version: &str) -> Option<Vec<i64>> {
    let head = version.split(['-', '+']).next().unwrap_or("");
    head.split('.')
        .map(|p| {
            if p.is_empty() || !p.bytes().all(|b| b.is_ascii_digit()) {
                None
            } else {
                p.parse::<i64>().ok()
            }
        })
        .collect()
}

fn compare(a: &str, b: &str) -> Option<i64> {
    let x = parts(a)?;
    let y = parts(b)?;
    for i in 0..x.len().max(y.len()) {
        let d = x.get(i).copied().unwrap_or(0) - y.get(i).copied().unwrap_or(0);
        if d != 0 {
            return Some(d);
        }
    }
    Some(0)
}

/// Pending notes as flattened [note index, item count, item indices...]
/// groups, newest first as given. Empty means nothing to show; [-1]
/// declines to the Dart original. Item platform masks are flattened in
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
    if seen_present {
        match compare(&versions[0], &seen) {
            Some(d) if d <= 0 => return Vec::new(),
            Some(_) => {}
            None => return vec![-1],
        }
    }
    let mut plan = Vec::new();
    let mut offset = 0usize;
    for (note, version) in versions.iter().enumerate() {
        let count = item_counts[note] as usize;
        let masks = &item_platform_masks[offset..offset + count];
        offset += count;
        if seen_present {
            match compare(version, &seen) {
                Some(d) if d > 0 => {}
                Some(_) => continue,
                None => return vec![-1],
            }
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
        // Non-plain version declines.
        assert_eq!(plan(true, "1.0.x", 0), vec![-1]);
        // Ragged input declines.
        assert_eq!(
            whats_new_pending_plan(vec!["1.1.0".into()], vec![2], vec![-1], true, false, "".into(), 0),
            vec![-1]
        );
    }
}
