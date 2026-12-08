//! Chat scroll state plans from `lib/core/utils/chat_history_scroll.dart`.
//!
//! The Dart coordinator/affordance objects keep their fields; Rust
//! decides each transition and Dart applies it. Dart keeps the
//! original transitions as fallback when the native library is
//! unavailable.

/// Dart `ChatScrollCoordinator.isNearEnd`.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_scroll_is_near_end(pixels: f64, max_scroll_extent: f64, threshold: f64) -> i32 {
    i32::from(pixels >= max_scroll_extent - threshold)
}

/// Coordinator transition plan:
/// `[consumed, streaming, follow, has_target, should_follow]`.
/// Events: 0 consume initial, 1 begin streaming, 2 user scroll,
/// 3 content changed, 4 end streaming, 5 cancel streaming.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_scroll_coordinator_plan(
    consumed: bool,
    streaming: bool,
    follow: bool,
    event: i32,
    is_near_end: bool,
) -> Vec<i32> {
    let (mut consumed, mut streaming, mut follow) = (consumed, streaming, follow);
    let mut target = false;
    match event {
        0 => {
            if !consumed {
                consumed = true;
                target = true;
            }
        }
        1 => {
            if !streaming {
                streaming = true;
                follow = is_near_end;
            }
        }
        2 => {
            if streaming {
                follow = is_near_end;
            }
        }
        3 => target = streaming && follow,
        4 => {
            target = streaming && follow;
            streaming = false;
            follow = false;
        }
        5 => {
            streaming = false;
            follow = false;
        }
        _ => return vec![-1],
    }
    vec![
        i32::from(consumed),
        i32::from(streaming),
        i32::from(follow),
        i32::from(target),
        i32::from(streaming && follow),
    ]
}

/// Affordance position plan: `[is_at_end, is_visible, count, changed]`.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn chat_scroll_affordance_plan(
    is_at_end: bool,
    is_visible: bool,
    count: i32,
    pixels: f64,
    max_scroll_extent: f64,
    show_threshold: f64,
    end_tolerance: f64,
    clear_unread_at_end: bool,
) -> Vec<i32> {
    let raw_distance = max_scroll_extent - pixels;
    // Dart `(max - pixels).clamp(0, double.infinity)`; NaN stays NaN.
    let distance = if raw_distance < 0.0 { 0.0 } else { raw_distance };
    let next_at_end = distance <= end_tolerance;
    let next_visible = distance > show_threshold;
    let next_count = if next_at_end && clear_unread_at_end {
        0
    } else {
        count
    };
    vec![
        i32::from(next_at_end),
        i32::from(next_visible),
        next_count,
        i32::from(
            is_at_end != next_at_end || is_visible != next_visible || count != next_count,
        ),
    ]
}

/// Affordance register plan: `[count, changed]`.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_scroll_register_plan(count: i32, will_follow: bool) -> Vec<i32> {
    if will_follow {
        vec![count, 0]
    } else {
        vec![count + 1, 1]
    }
}

/// Dart `buildRestChatHistory` selection plan, flattened per message:
/// `[role_code, content_code, ...]`, role 0 keep / 1 default user,
/// content 0 wire / 1 content / 2 empty. `[-1]` declines.
#[flutter_rust_bridge::frb(sync)]
pub fn chat_rest_history_plan(
    has_role: Vec<bool>,
    role_is_user: Vec<bool>,
    has_wire_content: Vec<bool>,
    has_content: Vec<bool>,
) -> Vec<i32> {
    let len = has_role.len();
    if role_is_user.len() != len || has_wire_content.len() != len || has_content.len() != len {
        return vec![-1];
    }
    let mut plan = Vec::with_capacity(len * 2);
    for index in 0..len {
        plan.push(i32::from(!has_role[index]));
        plan.push(if role_is_user[index] && has_wire_content[index] {
            0
        } else if has_content[index] {
            1
        } else {
            2
        });
    }
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coordinator_transitions_match_dart() {
        assert_eq!(
            chat_scroll_coordinator_plan(false, false, false, 0, false),
            vec![1, 0, 0, 1, 0]
        );
        assert_eq!(
            chat_scroll_coordinator_plan(true, false, false, 0, false),
            vec![1, 0, 0, 0, 0]
        );
        assert_eq!(
            chat_scroll_coordinator_plan(true, false, false, 1, true),
            vec![1, 1, 1, 0, 1]
        );
        // Begin while already streaming is a no-op.
        assert_eq!(
            chat_scroll_coordinator_plan(true, true, false, 1, true),
            vec![1, 1, 0, 0, 0]
        );
        assert_eq!(
            chat_scroll_coordinator_plan(true, true, true, 4, false),
            vec![1, 0, 0, 1, 0]
        );
        assert_eq!(chat_scroll_is_near_end(800.0, 1000.0, 200.0), 1);
        assert_eq!(chat_scroll_is_near_end(799.0, 1000.0, 200.0), 0);
    }

    #[test]
    fn affordance_transitions_match_dart() {
        // At the end: clears unread, hides.
        assert_eq!(
            chat_scroll_affordance_plan(false, true, 3, 1000.0, 1000.0, 200.0, 1.0, true),
            vec![1, 0, 0, 1]
        );
        // Far from the end: visible, unread kept.
        assert_eq!(
            chat_scroll_affordance_plan(true, false, 2, 0.0, 1000.0, 200.0, 1.0, true),
            vec![0, 1, 2, 1]
        );
        // Overscroll clamps distance to zero.
        assert_eq!(
            chat_scroll_affordance_plan(true, false, 0, 1100.0, 1000.0, 200.0, 1.0, true),
            vec![1, 0, 0, 0]
        );
        assert_eq!(chat_scroll_register_plan(2, true), vec![2, 0]);
        assert_eq!(chat_scroll_register_plan(2, false), vec![3, 1]);
    }

    #[test]
    fn rest_history_plan_matches_dart() {
        assert_eq!(
            chat_rest_history_plan(
                vec![true, false, true],
                vec![true, false, false],
                vec![true, false, true],
                vec![true, false, true],
            ),
            vec![0, 0, 1, 2, 0, 1]
        );
    }
}
