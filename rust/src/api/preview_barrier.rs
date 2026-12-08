//! Preview-peer answer plans and connection mutation barrier counts.
//!
//! Socket entries, identity epochs, listeners and Dart originals stay in
//! Dart. Preview plan: first element 0 means no answer, 1 read,
//! 2 elements, 3 scroll, followed by clamped start, count and amount.

fn clamped(is_int: bool, value: f64, fallback: i32, min: i32, max: i32) -> i32 {
    if !is_int || !value.is_finite() {
        return fallback;
    }
    if value < min as f64 {
        min
    } else if value > max as f64 {
        max
    } else {
        value as i32
    }
}

#[allow(clippy::too_many_arguments)]
fn preview_plan(
    replayed: bool,
    method: &str,
    has_entry: bool,
    profile_present: bool,
    profile_matches: bool,
    action: &str,
    start_is_int: bool,
    start: f64,
    count_is_int: bool,
    count: f64,
    amount_is_int: bool,
    amount: f64,
) -> Vec<i32> {
    if replayed || (method != "preview.read" && method != "preview.act") {
        return vec![0];
    }
    if !has_entry || (profile_present && !profile_matches) {
        return vec![0];
    }
    let code = if method == "preview.read" {
        1
    } else {
        match action {
            "elements" => 2,
            "scroll" => 3,
            _ => return vec![0],
        }
    };
    vec![
        code,
        clamped(start_is_int, start, 0, 0, 2_000_000),
        clamped(count_is_int, count, 24_000, 1, 24_000),
        clamped(amount_is_int, amount, 400, -1_200, 1_200),
    ]
}

/// Preview answer plan. action is empty when absent or not a string.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn preview_answer_plan(
    replayed: bool,
    method: String,
    has_entry: bool,
    profile_present: bool,
    profile_matches: bool,
    action: String,
    start_is_int: bool,
    start: f64,
    count_is_int: bool,
    count: f64,
    amount_is_int: bool,
    amount: f64,
) -> Vec<i32> {
    preview_plan(
        replayed,
        &method,
        has_entry,
        profile_present,
        profile_matches,
        &action,
        start_is_int,
        start,
        count_is_int,
        count,
        amount_is_int,
        amount,
    )
}

/// Pending count after a mutation begins for one connection.
#[flutter_rust_bridge::frb(sync)]
pub fn barrier_begin_count(present: bool, count: i32) -> i32 {
    if present {
        count + 1
    } else {
        1
    }
}

/// Release plan: remaining count and 1 when the entry must be removed.
#[flutter_rust_bridge::frb(sync)]
pub fn barrier_release_plan(count: i32) -> Vec<i32> {
    let remaining = count - 1;
    vec![remaining, i32::from(remaining == 0)]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preview_gates_and_clamps() {
        assert_eq!(
            preview_plan(true, "preview.read", true, false, false, "", false, 0.0, false, 0.0, false, 0.0),
            vec![0]
        );
        assert_eq!(
            preview_plan(false, "preview.act", true, true, false, "scroll", false, 0.0, false, 0.0, false, 0.0),
            vec![0]
        );
        assert_eq!(
            preview_plan(false, "preview.act", true, false, false, "nope", false, 0.0, false, 0.0, false, 0.0),
            vec![0]
        );
        assert_eq!(
            preview_plan(
                false,
                "preview.read",
                true,
                false,
                false,
                "",
                true,
                -5.0,
                true,
                999_999.0,
                true,
                -9_999.0
            ),
            vec![1, 0, 24_000, -1_200]
        );
        assert_eq!(
            preview_plan(false, "preview.act", true, true, true, "elements", false, 0.0, false, 0.0, false, 0.0),
            vec![2, 0, 24_000, 400]
        );
    }

    #[test]
    fn barrier_counts() {
        assert_eq!(barrier_begin_count(false, 0), 1);
        assert_eq!(barrier_begin_count(true, 2), 3);
        assert_eq!(barrier_release_plan(1), vec![0, 1]);
        assert_eq!(barrier_release_plan(3), vec![2, 0]);
    }
}
