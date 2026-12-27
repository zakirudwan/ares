//! Chat-history window and Quick-chat lifecycle decisions. Dart keeps
//! fetching, row maps, SharedPreferences, JSON and the original
//! implementations as fallback.

const LIMIT: f64 = 9_007_199_254_740_992.0;

fn exact(v: f64) -> bool {
    v.is_finite() && v.abs() <= LIMIT
}

fn is_ascii_ws(b: u8) -> bool {
    matches!(b, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r')
}

/// `_rowId` for non-int values: [1, id], [0] no id, [-1] decline.
/// Numbers: finite integral only. Text: Dart `int.tryParse` parity
/// (ASCII trim, sign, `0x` hex, i64 overflow is null); a non-ASCII
/// edge declines so Unicode trim stays Dart's.
#[flutter_rust_bridge::frb(sync)]
pub fn history_row_id_plan(is_num: bool, num_value: f64, text: String) -> Vec<f64> {
    if is_num {
        if num_value.is_finite() && num_value == num_value.trunc() {
            if exact(num_value) {
                return vec![1.0, num_value];
            }
            return vec![-1.0];
        }
        return vec![0.0];
    }
    if text.chars().next().is_some_and(|c| !c.is_ascii())
        || text.chars().next_back().is_some_and(|c| !c.is_ascii())
    {
        return vec![-1.0];
    }
    let t = text.trim_matches(|c: char| c.is_ascii() && is_ascii_ws(c as u8));
    if t.is_empty() || !t.is_ascii() {
        return vec![0.0];
    }
    let (neg, rest) = match t.strip_prefix('-') {
        Some(r) => (true, r),
        None => (false, t.strip_prefix('+').unwrap_or(t)),
    };
    let (radix, digits) = match rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X")) {
        Some(r) => (16, r),
        None => (10, rest),
    };
    if digits.is_empty() {
        return vec![0.0];
    }
    let mut value: i128 = 0;
    for b in digits.bytes() {
        let Some(d) = (b as char).to_digit(radix) else {
            return vec![0.0];
        };
        value = value * i128::from(radix) + i128::from(d);
        if value > i128::from(i64::MAX) + 1 {
            return vec![0.0];
        }
    }
    let signed = if neg { -value } else { value };
    if signed > i128::from(i64::MAX) || signed < i128::from(i64::MIN) {
        return vec![0.0];
    }
    #[allow(clippy::cast_precision_loss)]
    let as_f64 = signed as f64;
    if exact(as_f64) {
        vec![1.0, as_f64]
    } else {
        vec![-1.0]
    }
}

/// Archived-by-cut test: 1 archived, 0 not, -1 decline inexact.
#[flutter_rust_bridge::frb(sync)]
pub fn history_archived_code(has_id: bool, id: f64, from: f64, through: f64) -> i32 {
    if !has_id {
        return 0;
    }
    if !exact(id) || !exact(from) || !exact(through) {
        return -1;
    }
    i32::from(id >= from && id <= through)
}

/// `_merge` plan over combined older+newer ids (`has` marks a durable
/// id): indices of the id-sorted, later-wins rows, then -1, then the
/// newer rows without an id. [-2] declines ragged/inexact input.
#[flutter_rust_bridge::frb(sync)]
pub fn history_merge_plan(
    ids: Vec<f64>,
    has: Vec<bool>,
    newer_start: i32,
    has_cut: bool,
    cut_from: f64,
    cut_through: f64,
) -> Vec<i32> {
    if ids.len() != has.len()
        || newer_start < 0
        || usize::try_from(newer_start).map_or(true, |s| s > ids.len())
        || (has_cut && (!exact(cut_from) || !exact(cut_through)))
    {
        return vec![-2];
    }
    let mut by_id: Vec<(i64, i32)> = Vec::new();
    for (i, (&id, &present)) in ids.iter().zip(&has).enumerate() {
        if !present {
            continue;
        }
        if !exact(id) {
            return vec![-2];
        }
        if has_cut && id >= cut_from && id <= cut_through {
            continue;
        }
        #[allow(clippy::cast_possible_truncation)]
        let key = id as i64;
        #[allow(clippy::cast_possible_truncation, clippy::cast_possible_wrap)]
        let idx = i as i32;
        // Adaptive dedup: linear find while few unique ids (dense
        // path unchanged); past 64 unique, push only and let the
        // sort below resolve later-wins, avoiding O(n*u) finds.
        if by_id.len() <= 64 {
            if let Some(slot) = by_id.iter_mut().find(|(k, _)| *k == key) {
                slot.1 = idx;
            } else {
                by_id.push((key, idx));
            }
        } else {
            by_id.push((key, idx));
        }
    }
    by_id.sort_unstable_by_key(|&(k, i)| (k, i));
    let mut out: Vec<i32> = Vec::with_capacity(by_id.len());
    for (j, &(k, i)) in by_id.iter().enumerate() {
        // Keep the last entry of each key run (largest idx).
        if by_id.get(j + 1).is_none_or(|&(next_k, _)| next_k != k) {
            out.push(i);
        }
    }
    out.push(-1);
    let start = usize::try_from(newer_start).unwrap_or(0);
    for (i, &present) in has.iter().enumerate().skip(start) {
        if !present {
            #[allow(clippy::cast_possible_truncation, clippy::cast_possible_wrap)]
            out.push(i as i32);
        }
    }
    out
}

/// `acceptRecent` cursor plan: [older_offset, has_older, initialized]
/// as f64 codes, or [-1] decline. Previous/incoming ids are the
/// durable ids only; previous_max folds from 0 in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn history_accept_plan(
    initialized: bool,
    older_offset: f64,
    raw_count: f64,
    batch_has_older: bool,
    was_has_older: bool,
    previous_ids: Vec<f64>,
    incoming_ids: Vec<f64>,
) -> Vec<f64> {
    if !exact(older_offset)
        || !exact(raw_count)
        || previous_ids.iter().any(|v| !exact(*v))
        || incoming_ids.iter().any(|v| !exact(*v))
    {
        return vec![-1.0];
    }
    if !initialized {
        return vec![raw_count, f64::from(batch_has_older), 1.0];
    }
    let previous_max = previous_ids.iter().fold(0.0f64, |m, id| m.max(*id));
    let disjoint = !incoming_ids.is_empty()
        && !previous_ids.is_empty()
        && !incoming_ids.iter().any(|id| previous_ids.contains(id));
    let offset = if disjoint {
        raw_count
    } else {
        // Dart counts incoming ids (with duplicates) above previous_max.
        #[allow(clippy::cast_precision_loss)]
        let fresh = incoming_ids.iter().filter(|id| **id > previous_max).count() as f64;
        older_offset + fresh
    };
    vec![
        offset,
        f64::from(batch_has_older || was_has_older),
        1.0,
    ]
}

/// `applyRewind` plan: [through, kept indices..., -1, older_offset],
/// or [-2] decline. Rows without an id are dropped, as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn history_rewind_plan(
    ids: Vec<f64>,
    has: Vec<bool>,
    from: f64,
    has_through: bool,
    through: f64,
    older_offset: f64,
) -> Vec<f64> {
    if ids.len() != has.len() || !exact(from) || !exact(older_offset) || (has_through && !exact(through))
    {
        return vec![-2.0];
    }
    let mut newest = from;
    for (&id, &present) in ids.iter().zip(&has) {
        if present {
            if !exact(id) {
                return vec![-2.0];
            }
            newest = newest.max(id);
        }
    }
    let cut_through = if has_through && through > newest {
        through
    } else {
        newest
    };
    let mut out = vec![cut_through];
    let mut kept = 0usize;
    for (i, (&id, &present)) in ids.iter().zip(&has).enumerate() {
        if present && !(id >= from && id <= cut_through) {
            #[allow(clippy::cast_precision_loss)]
            out.push(i as f64);
            kept += 1;
        }
    }
    #[allow(clippy::cast_precision_loss)]
    let removed = (ids.len() - kept) as f64;
    out.push(-1.0);
    out.push(if removed >= older_offset {
        0.0
    } else {
        older_offset - removed
    });
    out
}

/// Cold-scan gate: 1 scan older pages. needs_context: -1 no callback,
/// 0 false, 1 true.
#[flutter_rust_bridge::frb(sync)]
pub fn history_scan_gate_code(initialized: bool, force_cold: bool, needs_context: i32) -> i32 {
    i32::from(!initialized || force_cold || needs_context == 1)
}

/// Stop-scan test once both bubble sides show and no more context is
/// owed: 1 stop.
#[flutter_rust_bridge::frb(sync)]
pub fn history_scan_stop_code(has_user: bool, has_assistant: bool, needs_context: i32) -> i32 {
    i32::from(has_user && has_assistant && needs_context != 1)
}

/// QuickChatStatus index (active 0, archived 1, promoted 2), -1 never
/// Quick, -2 decline inexact times. The deadline itself is not past.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_status_code(promoted: bool, has_expiry: bool, expiry_ms: f64, now_ms: f64) -> i32 {
    if promoted {
        return 2;
    }
    if !has_expiry {
        return -1;
    }
    if !exact(expiry_ms) || !exact(now_ms) {
        return -2;
    }
    i32::from(now_ms > expiry_ms)
}

/// Record gate: 1 save a new timer, 0 keep the existing/promoted one.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_record_code(promoted: bool, exists: bool) -> i32 {
    i32::from(!promoted && !exists)
}

/// Promote gate: 1 save, 0 untouched (never Quick or already kept).
#[flutter_rust_bridge::frb(sync)]
pub fn quick_promote_code(exists: bool, promoted: bool) -> i32 {
    i32::from(exists && !promoted)
}

/// Prune keep test: live rows and unexpired records stay; a promoted
/// record without expiry goes once its chat is gone. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_prune_keep_code(live: bool, has_expiry: bool, expiry_ms: f64, now_ms: f64) -> i32 {
    if live {
        return 1;
    }
    if !has_expiry {
        return 0;
    }
    if !exact(expiry_ms) || !exact(now_ms) {
        return -1;
    }
    i32::from(now_ms <= expiry_ms)
}

/// `_requireId`: ["1", trimmed], ["0"] blank, ["-1"] decline when a
/// non-ASCII edge makes Dart's Unicode trim authoritative.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_require_id_plan(session_id: String) -> Vec<String> {
    let trimmed = session_id.trim_matches(|c: char| c.is_ascii() && is_ascii_ws(c as u8));
    if trimmed.is_empty() {
        if session_id.chars().any(|c| !c.is_ascii()) {
            return vec!["-1".to_string()];
        }
        return vec!["0".to_string()];
    }
    if trimmed.chars().next().is_some_and(|c| !c.is_ascii())
        || trimmed.chars().next_back().is_some_and(|c| !c.is_ascii())
    {
        return vec!["-1".to_string()];
    }
    vec!["1".to_string(), trimmed.to_string()]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn history_decisions() {
        assert_eq!(history_row_id_plan(true, 7.0, String::new()), vec![1.0, 7.0]);
        assert_eq!(history_row_id_plan(true, 7.5, String::new()), vec![0.0]);
        assert_eq!(history_row_id_plan(false, 0.0, " 0x1f ".into()), vec![1.0, 31.0]);
        assert_eq!(history_row_id_plan(false, 0.0, "-3".into()), vec![1.0, -3.0]);
        assert_eq!(history_row_id_plan(false, 0.0, "12a".into()), vec![0.0]);
        assert_eq!(history_archived_code(true, 5.0, 5.0, 9.0), 1);
        assert_eq!(history_archived_code(false, 0.0, 5.0, 9.0), 0);
        // older [2,1], newer [2(updated), no-id] -> sorted 1(idx1),2(idx2), -1, 3
        assert_eq!(
            history_merge_plan(vec![2.0, 1.0, 2.0, 0.0], vec![true, true, true, false], 2, false, 0.0, 0.0),
            vec![1, 2, -1, 3]
        );
        // Fractional ids truncate to the same key, later wins.
        assert_eq!(
            history_merge_plan(vec![1.5, 1.9, -1.5, -1.9, -0.0, 0.0], vec![true; 6], 6, false, 0.0, 0.0),
            vec![3, 5, 1, -1]
        );
        // Inexact present inside the cut still declines; has=false ignored.
        assert_eq!(
            history_merge_plan(vec![f64::INFINITY], vec![true], 1, true, 0.0, 10.0),
            vec![-2]
        );
        assert_eq!(
            history_merge_plan(vec![f64::INFINITY, 1.0], vec![false, true], 2, false, 0.0, 0.0),
            vec![1, -1]
        );
        // Ragged / newer_start past the end decline.
        assert_eq!(history_merge_plan(vec![1.0], vec![true, true], 1, false, 0.0, 0.0), vec![-2]);
        assert_eq!(history_merge_plan(vec![1.0], vec![true], 2, false, 0.0, 0.0), vec![-2]);
        // Later-wins across the 64-unique adaptive threshold: 70 unique
        // ids, then duplicates of the first and a mid id win by index.
        let mut ids: Vec<f64> = (0..70).map(|i| i as f64).collect();
        ids.push(0.0);
        ids.push(65.0);
        let plan = history_merge_plan(ids, vec![true; 72], 72, false, 0.0, 0.0);
        assert_eq!(plan.len(), 71);
        assert_eq!(plan[0], 70);
        assert_eq!(plan[65], 71);
        assert_eq!(plan[70], -1);
        assert_eq!(
            history_accept_plan(false, 0.0, 50.0, true, false, vec![], vec![1.0]),
            vec![50.0, 1.0, 1.0]
        );
        // disjoint window restarts the cursor
        assert_eq!(
            history_accept_plan(true, 50.0, 50.0, false, true, vec![1.0], vec![99.0]),
            vec![50.0, 1.0, 1.0]
        );
        assert_eq!(
            history_rewind_plan(vec![1.0, 2.0, 3.0], vec![true; 3], 2.0, false, 0.0, 10.0),
            vec![3.0, 0.0, -1.0, 8.0]
        );
        assert_eq!(history_scan_gate_code(true, false, -1), 0);
        assert_eq!(history_scan_stop_code(true, true, 0), 1);
    }

    #[test]
    fn quick_decisions() {
        assert_eq!(quick_status_code(false, true, 100.0, 100.0), 0);
        assert_eq!(quick_status_code(false, true, 100.0, 101.0), 1);
        assert_eq!(quick_status_code(true, false, 0.0, 0.0), 2);
        assert_eq!(quick_status_code(false, false, 0.0, 0.0), -1);
        assert_eq!(quick_record_code(true, false), 0);
        assert_eq!(quick_promote_code(true, false), 1);
        assert_eq!(quick_prune_keep_code(false, true, 100.0, 100.0), 1);
        assert_eq!(quick_prune_keep_code(false, false, 0.0, 0.0), 0);
        assert_eq!(quick_require_id_plan(" abc ".into()), vec!["1", "abc"]);
        assert_eq!(quick_require_id_plan("  ".into()), vec!["0"]);
    }
}
