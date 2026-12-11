//! Pure decisions from `core/widgets/gateway_insight_card.dart`.
//! Only flags/codes/counts cross; text/id/title/model/l10n stay Dart.
//! Notice kind index contract (GatewayNoticeKind order, do not reorder):
//! background=0 review=1.
//! Tri-state bool contract: -1=null, 0=false, 1=true.

#[flutter_rust_bridge::frb(sync)]
pub fn gic_pinned_changed_code(pinned_changed: bool) -> i64 {
    if pinned_changed {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_reasoning_sync_code(
    user_expanded_nonnull: bool,
    controller_expanded: bool,
    initially_expanded: bool,
) -> i64 {
    if user_expanded_nonnull || controller_expanded == initially_expanded {
        0
    } else if initially_expanded {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_expansion_changed_code(syncing: bool) -> i64 {
    if syncing {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_reasoning_initial_code(user_expanded_code: i64, initially_expanded: bool) -> i64 {
    match user_expanded_code {
        0 => 0,
        1 => 1,
        _ => {
            if initially_expanded {
                1
            } else {
                0
            }
        }
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_notice_icon_code(kind_idx: i64) -> i64 {
    if kind_idx == 0 {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_subagent_status_color_code(
    has_failures: bool,
    has_interrupted_status: bool,
    has_cancelled_status: bool,
    all_succeeded: bool,
    complete: bool,
) -> i64 {
    if has_failures {
        0
    } else if has_interrupted_status {
        1
    } else if has_cancelled_status {
        2
    } else if all_succeeded {
        3
    } else if complete {
        2
    } else {
        4
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_subagent_leading_icon_code(
    any_failed: bool,
    any_interrupted: bool,
    complete: bool,
) -> i64 {
    if any_failed {
        0
    } else if any_interrupted {
        1
    } else if complete {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_subagent_title_code(complete: bool, every_succeeded: bool) -> i64 {
    if complete {
        if every_succeeded {
            0
        } else {
            1
        }
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_subagent_initial_code(pinned_expansion_code: i64) -> i64 {
    if pinned_expansion_code == 1 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_subagent_tap_code(has_on_open_task: bool) -> i64 {
    if has_on_open_task {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_activity_leading_code(
    is_complete: bool,
    failed: bool,
    cancelled_status: bool,
    interrupted: bool,
    succeeded: bool,
) -> i64 {
    if !is_complete {
        0
    } else if failed {
        1
    } else if cancelled_status {
        2
    } else if interrupted {
        3
    } else if succeeded {
        4
    } else {
        5
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gic_activity_status_color_code(
    failed: bool,
    cancelled_status: bool,
    interrupted: bool,
    succeeded: bool,
    is_complete: bool,
) -> i64 {
    if failed {
        0
    } else if cancelled_status {
        1
    } else if interrupted {
        2
    } else if succeeded {
        3
    } else if is_complete {
        1
    } else {
        4
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gateway_insight_card_decisions() {
        assert_eq!(gic_pinned_changed_code(true), 1);
        assert_eq!(gic_pinned_changed_code(false), 0);
        assert_eq!(gic_reasoning_sync_code(true, false, true), 0);
        assert_eq!(gic_reasoning_sync_code(false, true, true), 0);
        assert_eq!(gic_reasoning_sync_code(false, false, true), 1);
        assert_eq!(gic_reasoning_sync_code(false, true, false), 2);
        assert_eq!(gic_expansion_changed_code(true), 0);
        assert_eq!(gic_expansion_changed_code(false), 1);
        assert_eq!(gic_reasoning_initial_code(-1, true), 1);
        assert_eq!(gic_reasoning_initial_code(0, true), 0);
        assert_eq!(gic_reasoning_initial_code(1, false), 1);
        assert_eq!(gic_notice_icon_code(0), 0);
        assert_eq!(gic_notice_icon_code(1), 1);
        // Empty list: every() true, any() false -> success wins over complete.
        assert_eq!(
            gic_subagent_status_color_code(false, false, false, true, true),
            3
        );
        assert_eq!(
            gic_subagent_status_color_code(true, true, true, true, true),
            0
        );
        assert_eq!(
            gic_subagent_status_color_code(false, true, true, false, false),
            1
        );
        assert_eq!(
            gic_subagent_status_color_code(false, false, true, false, true),
            2
        );
        assert_eq!(
            gic_subagent_status_color_code(false, false, false, false, true),
            2
        );
        assert_eq!(
            gic_subagent_status_color_code(false, false, false, false, false),
            4
        );
        assert_eq!(gic_subagent_leading_icon_code(true, true, true), 0);
        assert_eq!(gic_subagent_leading_icon_code(false, true, true), 1);
        assert_eq!(gic_subagent_leading_icon_code(false, false, true), 2);
        assert_eq!(gic_subagent_leading_icon_code(false, false, false), 3);
        assert_eq!(gic_subagent_title_code(true, true), 0);
        assert_eq!(gic_subagent_title_code(true, false), 1);
        assert_eq!(gic_subagent_title_code(false, true), 2);
        assert_eq!(gic_subagent_initial_code(-1), 0);
        assert_eq!(gic_subagent_initial_code(0), 0);
        assert_eq!(gic_subagent_initial_code(1), 1);
        assert_eq!(gic_subagent_tap_code(true), 1);
        assert_eq!(gic_subagent_tap_code(false), 0);
        assert_eq!(gic_activity_leading_code(false, true, true, true, true), 0);
        assert_eq!(gic_activity_leading_code(true, true, true, true, true), 1);
        assert_eq!(gic_activity_leading_code(true, false, true, true, true), 2);
        assert_eq!(
            gic_activity_leading_code(true, false, false, true, true),
            3
        );
        assert_eq!(
            gic_activity_leading_code(true, false, false, false, true),
            4
        );
        assert_eq!(
            gic_activity_leading_code(true, false, false, false, false),
            5
        );
        assert_eq!(gic_activity_status_color_code(true, true, true, true, true), 0);
        assert_eq!(
            gic_activity_status_color_code(false, true, true, true, true),
            1
        );
        assert_eq!(
            gic_activity_status_color_code(false, false, true, true, true),
            2
        );
        assert_eq!(
            gic_activity_status_color_code(false, false, false, true, true),
            3
        );
        assert_eq!(
            gic_activity_status_color_code(false, false, false, false, true),
            1
        );
        assert_eq!(
            gic_activity_status_color_code(false, false, false, false, false),
            4
        );
    }
}
