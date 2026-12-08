//! Tool-activity group pin plans.
//!
//! Dart keeps the pin and alias maps plus the original
//! trim/merge logic as fallback. Only the eviction counts
//! and merge-missing decisions move.

/// Eviction counts as [pins, aliases]: how many oldest
/// entries Dart removes from the front of each map.
#[flutter_rust_bridge::frb(sync)]
pub fn pins_trim_counts(pin_len: i32, alias_len: i32, max_pins: i32) -> Vec<i32> {
    let evict = |len: i32| if len > max_pins { len - max_pins } else { 0 };
    vec![evict(pin_len), evict(alias_len)]
}

/// Indices of incoming keys Dart inserts with putIfAbsent:
/// keys absent from existing and not repeated earlier in
/// incoming (the first insert wins).
#[flutter_rust_bridge::frb(sync)]
pub fn pins_merge_plan(existing: Vec<String>, incoming: Vec<String>) -> Vec<i32> {
    let mut seen: Vec<&str> = existing.iter().map(|s| s.as_str()).collect();
    let mut plan = Vec::new();
    for (index, key) in incoming.iter().enumerate() {
        if !seen.contains(&key.as_str()) {
            seen.push(key.as_str());
            plan.push(index as i32);
        }
    }
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn pins_plans_match_dart() {
        assert_eq!(pins_trim_counts(100, 100, 100), vec![0, 0]);
        assert_eq!(pins_trim_counts(103, 99, 100), vec![3, 0]);
        assert_eq!(pins_trim_counts(0, 250, 100), vec![0, 150]);
        assert_eq!(pins_merge_plan(v(&["a", "b"]), v(&["b", "c", "c", "d"])), vec![1, 3]);
        assert_eq!(pins_merge_plan(v(&[]), v(&["x"])), vec![0]);
        assert_eq!(pins_merge_plan(v(&["x"]), v(&[])), Vec::<i32>::new());
    }
}
