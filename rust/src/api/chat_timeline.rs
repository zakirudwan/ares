//! Port of the bounding plan in `ChatTimeline._with`
//! (`lib/core/models/chat_timeline.dart`).
//!
//! Returns, per input run, how many trailing UTF-16 code units to keep,
//! or -1 to drop the run. Tool runs are always kept within the run cap;
//! text/reasoning share the code-unit budget from the newest run back.

#[flutter_rust_bridge::frb(sync)]
pub fn timeline_bound_plan(
    is_tool: Vec<bool>,
    text_lengths: Vec<i64>,
    max_runs: i32,
    max_text_code_units: i32,
) -> Vec<i64> {
    let n = is_tool.len();
    let start = if (n as i32) > max_runs {
        (n as i32 - max_runs) as usize
    } else {
        0
    };
    let mut plan = vec![-1i64; n];
    let mut budget = max_text_code_units as i64;
    for i in (start..n).rev() {
        if is_tool[i] {
            plan[i] = text_lengths.get(i).copied().unwrap_or(0);
        } else if budget > 0 {
            let len = text_lengths.get(i).copied().unwrap_or(0);
            let keep = len.min(budget);
            budget -= keep;
            plan[i] = keep;
        }
    }
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn golden_bound_plan() {
        // Under both caps everything is kept whole.
        assert_eq!(
            timeline_bound_plan(vec![false, true, false], vec![3, 0, 4], 1024, 100),
            vec![3, 0, 4]
        );
        // Run cap drops from the front.
        assert_eq!(
            timeline_bound_plan(vec![false, false, true], vec![1, 1, 0], 2, 100),
            vec![-1, 1, 0]
        );
        // Text budget is spent newest-first; tools never consume it,
        // and a partially kept run keeps its trailing units.
        assert_eq!(
            timeline_bound_plan(
                vec![false, true, false, false],
                vec![10, 0, 10, 10],
                1024,
                15
            ),
            vec![-1, 0, 5, 10]
        );
        // Zero budget drops text but keeps tools.
        assert_eq!(
            timeline_bound_plan(vec![false, true], vec![5, 0], 1024, 0),
            vec![-1, 0]
        );
    }
}
