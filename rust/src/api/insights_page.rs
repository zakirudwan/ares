//! Pure decisions from `nextgen/ui/insights_page.dart`.
//! Only flags/codes/counts cross; data/names/l10n/geometry stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngi_current(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_next_generation(generation: i64) -> i64 { generation + 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_body_code(error_present: bool, data_present: bool) -> i64 {
    if error_present { 0 } else if !data_present { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_n_code(is_num: bool) -> i64 { if is_num { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_totals_code(totals_is_map: bool) -> i64 { if totals_is_map { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_daily_visible(daily_not_empty: bool) -> bool { daily_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_cost_code(cost_zero: bool) -> i64 { if cost_zero { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_max_tokens_code(max_zero: bool) -> i64 { if max_zero { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_pick_max_code(candidate_greater: bool) -> i64 { if candidate_greater { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_ranked_is_list(rows_is_list: bool) -> bool { rows_is_list }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_ranked_take(count: i64) -> i64 { count.min(6) }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_skills_source_code(skills_is_map: bool) -> i64 { if skills_is_map { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_rank_card_visible(rows_empty: bool) -> bool { !rows_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_rank_pick_top_code(candidate_greater: bool) -> i64 { if candidate_greater { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_rank_name_code(name_present: bool, fallback_present: bool) -> i64 {
    if name_present { 0 } else if fallback_present { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_rank_value_code(top_zero: bool) -> i64 { if top_zero { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_error_code(is_timeout: bool) -> i64 { if is_timeout { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ngi_daily_present(daily_present: bool) -> bool { daily_present }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn insights_page_decisions() {
        assert!(ngi_current(true, true)); assert!(!ngi_current(false, true));
        assert!(!ngi_current(true, false)); assert_eq!(ngi_next_generation(0), 1);
        assert_eq!(ngi_body_code(true, false), 0); assert_eq!(ngi_body_code(true, true), 0);
        assert_eq!(ngi_body_code(false, false), 1); assert_eq!(ngi_body_code(false, true), 2);
        assert_eq!(ngi_n_code(true), 0); assert_eq!(ngi_n_code(false), 1);
        assert_eq!(ngi_totals_code(true), 0); assert_eq!(ngi_totals_code(false), 1);
        assert!(ngi_daily_visible(true)); assert!(!ngi_daily_visible(false));
        assert_eq!(ngi_cost_code(true), 0); assert_eq!(ngi_cost_code(false), 1);
        assert_eq!(ngi_max_tokens_code(true), 0); assert_eq!(ngi_max_tokens_code(false), 1);
        assert_eq!(ngi_pick_max_code(true), 0); assert_eq!(ngi_pick_max_code(false), 1);
        assert!(ngi_ranked_is_list(true)); assert!(!ngi_ranked_is_list(false));
        assert_eq!(ngi_ranked_take(0), 0); assert_eq!(ngi_ranked_take(6), 6);
        assert_eq!(ngi_ranked_take(9), 6);
        assert_eq!(ngi_skills_source_code(true), 0); assert_eq!(ngi_skills_source_code(false), 1);
        assert!(!ngi_rank_card_visible(true)); assert!(ngi_rank_card_visible(false));
        assert_eq!(ngi_rank_pick_top_code(true), 0); assert_eq!(ngi_rank_pick_top_code(false), 1);
        assert_eq!(ngi_rank_name_code(true, false), 0);
        assert_eq!(ngi_rank_name_code(false, true), 1);
        assert_eq!(ngi_rank_name_code(false, false), 2);
        assert_eq!(ngi_rank_value_code(true), 0); assert_eq!(ngi_rank_value_code(false), 1);
        assert_eq!(ngi_error_code(true), 0); assert_eq!(ngi_error_code(false), 1);
        assert!(ngi_daily_present(true)); assert!(!ngi_daily_present(false));
    }
}
