//! Pure decisions from `core/screens/workspace_workers_screen.dart`.
//! Only flags/codes/counts cross; text/id/goal/status/draft/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_bind_group(group_present: bool) -> bool { group_present }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_roster(stored_session_null: bool) -> bool { stored_session_null }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_load_groups(roster: bool) -> bool { roster }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_load_workers(roster: bool) -> bool { !roster }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_account_refresh(is_current: bool) -> bool { !is_current }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_rebind(owner_neq: bool, route_neq: bool, group_neq: bool) -> bool { owner_neq || route_neq || group_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_pop_close(did_pop: bool) -> bool { did_pop }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_snapshot_loading(state_done: bool) -> bool { !state_done }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_snapshot_failure(has_error: bool, target_current: bool) -> bool { has_error || !target_current }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_failure_reason_code(is_workspace_exception: bool, reason_index: i64) -> i64 { if is_workspace_exception { reason_index } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_failure_label_code(reason_index: i64) -> i64 { match reason_index { 3 => 0, 4 => 1, 2 => 2, 0 | 1 => 3, 8 => 4, _ => 5 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_empty_visible(groups_count: i64, workers_count: i64) -> bool { groups_count == 0 && workers_count == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_unattached_visible(attached: bool, children: i64) -> bool { !attached && children > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_group_openable(attached: bool, children: i64) -> bool { attached && children > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_workers_visible(workers_count: i64) -> bool { workers_count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_select_blocked(sending: bool, identical_selected: bool) -> bool { sending || identical_selected }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_steer_blocked(sending: bool, identical_selected: bool, draft_trim_empty: bool) -> bool { sending || !identical_selected || draft_trim_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_steer_continue(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_reset_sending(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_receipt_code(receipt_index: i64) -> i64 { if receipt_index == 0 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_steer_error_code(reason_index: i64) -> i64 { if reason_index == 3 || reason_index == 4 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_goal_code(goal_present_nonempty: bool) -> i64 { if goal_present_nonempty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_row_selected(identical: bool) -> bool { identical }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_worker_tappable(can_steer: bool, sending: bool) -> bool { can_steer && !sending }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_send_enabled(sending: bool, draft_trim_empty: bool) -> bool { !sending && !draft_trim_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_notice_visible(notice_present: bool) -> bool { notice_present }
#[flutter_rust_bridge::frb(sync)]
pub fn wwrk_status_label_code(status_index: i64) -> i64 { match status_index { 0 => 0, 1 | 2 => 1, 3..=5 => 2, 6 | 7 => 3, 8 | 9 => 4, 10..=13 => 5, _ => 6 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn workspace_workers_screen_decisions() {
        assert!(wwrk_bind_group(true)); assert!(!wwrk_bind_group(false));
        assert!(wwrk_roster(true)); assert!(!wwrk_roster(false));
        assert!(wwrk_load_groups(true)); assert!(!wwrk_load_groups(false));
        assert!(!wwrk_load_workers(true)); assert!(wwrk_load_workers(false));
        assert!(!wwrk_account_refresh(true)); assert!(wwrk_account_refresh(false));
        assert!(!wwrk_rebind(false,false,false));
        assert!(wwrk_rebind(true,false,false)); assert!(wwrk_rebind(false,true,false)); assert!(wwrk_rebind(false,false,true));
        assert!(wwrk_pop_close(true)); assert!(!wwrk_pop_close(false));
        assert!(!wwrk_snapshot_loading(true)); assert!(wwrk_snapshot_loading(false));
        assert!(wwrk_snapshot_failure(true,true)); assert!(wwrk_snapshot_failure(false,false));
        assert!(!wwrk_snapshot_failure(false,true));
        assert_eq!(wwrk_failure_reason_code(true,3),3); assert_eq!(wwrk_failure_reason_code(false,3),0);
        assert_eq!(wwrk_failure_label_code(3),0); assert_eq!(wwrk_failure_label_code(4),1);
        assert_eq!(wwrk_failure_label_code(2),2); assert_eq!(wwrk_failure_label_code(0),3);
        assert_eq!(wwrk_failure_label_code(1),3); assert_eq!(wwrk_failure_label_code(8),4);
        assert_eq!(wwrk_failure_label_code(5),5); assert_eq!(wwrk_failure_label_code(7),5);
        assert!(wwrk_empty_visible(0,0)); assert!(!wwrk_empty_visible(1,0)); assert!(!wwrk_empty_visible(0,1));
        assert!(wwrk_unattached_visible(false,1)); assert!(!wwrk_unattached_visible(false,0)); assert!(!wwrk_unattached_visible(true,2));
        assert!(wwrk_group_openable(true,1)); assert!(!wwrk_group_openable(true,0)); assert!(!wwrk_group_openable(false,1));
        assert!(wwrk_workers_visible(1)); assert!(!wwrk_workers_visible(0));
        assert!(wwrk_select_blocked(true,false)); assert!(wwrk_select_blocked(false,true)); assert!(!wwrk_select_blocked(false,false));
        assert!(wwrk_steer_blocked(true,true,false)); assert!(wwrk_steer_blocked(false,false,false));
        assert!(wwrk_steer_blocked(false,true,true)); assert!(!wwrk_steer_blocked(false,true,false));
        assert!(wwrk_steer_continue(true)); assert!(!wwrk_steer_continue(false));
        assert!(wwrk_reset_sending(true)); assert!(!wwrk_reset_sending(false));
        assert_eq!(wwrk_receipt_code(0),0); assert_eq!(wwrk_receipt_code(1),1);
        assert_eq!(wwrk_steer_error_code(3),0); assert_eq!(wwrk_steer_error_code(4),0); assert_eq!(wwrk_steer_error_code(0),1);
        assert_eq!(wwrk_goal_code(true),0); assert_eq!(wwrk_goal_code(false),1);
        assert!(wwrk_row_selected(true)); assert!(!wwrk_row_selected(false));
        assert!(wwrk_worker_tappable(true,false)); assert!(!wwrk_worker_tappable(true,true)); assert!(!wwrk_worker_tappable(false,false));
        assert!(wwrk_send_enabled(false,false)); assert!(!wwrk_send_enabled(true,false)); assert!(!wwrk_send_enabled(false,true));
        assert!(wwrk_notice_visible(true)); assert!(!wwrk_notice_visible(false));
        assert_eq!(wwrk_status_label_code(0),0);
        for i in 1..=2 { assert_eq!(wwrk_status_label_code(i),1); }
        for i in 3..=5 { assert_eq!(wwrk_status_label_code(i),2); }
        for i in 6..=7 { assert_eq!(wwrk_status_label_code(i),3); }
        for i in 8..=9 { assert_eq!(wwrk_status_label_code(i),4); }
        for i in 10..=13 { assert_eq!(wwrk_status_label_code(i),5); }
        assert_eq!(wwrk_status_label_code(-1),6);
    }
}
