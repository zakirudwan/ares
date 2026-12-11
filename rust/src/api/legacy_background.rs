//! Decision plans for `legacy_background_message.dart` Dart paths.
//! Flag/code/count only: message bodies and template text never cross;
//! Dart scans text and computes guarded flags in the original order.
//! A plan of -1 (impossible flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 false, 1 true. Chained task checks, at most one flag true.
    lbm_task_route(fixed_contains: bool, model_switch: bool, personality: bool, mcp: bool, delivery: bool, delegation: bool, template_any: bool) {
        let flags = [fixed_contains, model_switch, personality, mcp, delivery, delegation, template_any];
        if flags.iter().filter(|flag| **flag).count() > 1 { return -1; }
        i64::from(flags.iter().any(|flag| *flag))
    }
);
plan!(
    /// 0 false, 1 true. Process route; header 0 none, 1 completion,
    /// 2 watch, 3 heartbeat.
    lbm_process_route(single_frame: bool, notice_any: bool, has_newline: bool, header_code: i64, command_direct: bool, attribution_ok: bool, boundary_found: bool, output_after: bool) {
        if !(0..=3).contains(&header_code) { return -1; }
        if notice_any && !single_frame { return -1; }
        if has_newline && !(single_frame && !notice_any) { return -1; }
        if header_code != 0 && !has_newline { return -1; }
        if command_direct && header_code == 0 { return -1; }
        if attribution_ok && !(header_code != 0 && !command_direct) { return -1; }
        if boundary_found && !attribution_ok { return -1; }
        if output_after && !(command_direct || boundary_found) { return -1; }
        i64::from(notice_any || output_after)
    }
);
plan!(
    /// 0 false, 1 true. MCP reload value gate.
    lbm_mcp(envelope: bool, single_frame: bool, body_single_line: bool, value_no_tools: bool, value_tools_digits: bool) {
        if single_frame && !envelope { return -1; }
        if body_single_line && !single_frame { return -1; }
        if value_no_tools && !body_single_line { return -1; }
        if value_tools_digits && !(body_single_line && !value_no_tools) { return -1; }
        i64::from(value_no_tools || value_tools_digits)
    }
);
plan!(
    /// 0 false, 1 true. Delivery mirror gate.
    lbm_delivery(prefix_found: bool, boundary_valid: bool, name_clean: bool) {
        if boundary_valid && !prefix_found { return -1; }
        if name_clean && !boundary_valid { return -1; }
        i64::from(name_clean)
    }
);
plan!(
    /// 0 false, 1 true. Process completion header.
    lbm_completion_header(prefix_suffix_ok: bool, id_valid: bool, exit_valid: bool, status_known: bool, terminated_nonempty: bool, code_question: bool, code_digits: bool) {
        if id_valid && !prefix_suffix_ok { return -1; }
        if exit_valid && !id_valid { return -1; }
        if (status_known || terminated_nonempty) && !exit_valid { return -1; }
        if status_known && terminated_nonempty { return -1; }
        let status_ok = status_known || terminated_nonempty;
        if (code_question || code_digits) && !status_ok { return -1; }
        if code_question && code_digits { return -1; }
        i64::from(code_question || code_digits)
    }
);
plan!(
    /// 0 false, 1 true. Watch header.
    lbm_watch_header(prefix_suffix_ok: bool, id_valid: bool, pattern_at_id: bool, length_ok: bool) {
        if id_valid && !prefix_suffix_ok { return -1; }
        if pattern_at_id && !id_valid { return -1; }
        if length_ok && !pattern_at_id { return -1; }
        i64::from(length_ok)
    }
);
plan!(
    /// 0 false, 1 true. Heartbeat header chain.
    lbm_heartbeat_header(prefix_suffix_ok: bool, id_valid: bool, heartbeat_at_id: bool, age_valid: bool, seq_digits: bool, interval_valid: bool, interval_digits: bool) {
        if id_valid && !prefix_suffix_ok { return -1; }
        if heartbeat_at_id && !id_valid { return -1; }
        if age_valid && !heartbeat_at_id { return -1; }
        if seq_digits && !age_valid { return -1; }
        if interval_valid && !seq_digits { return -1; }
        if interval_digits && !interval_valid { return -1; }
        i64::from(interval_digits)
    }
);
plan!(
    /// 0 false, 1 failure, 2 complete loop, 3 batch loop, 4 false intro.
    lbm_delegation_kind(starts_prefix: bool, line_count: i64, failed_header: bool, complete_header: bool, batch_header: bool, batch_intro_ok: bool) {
        if line_count < 0 { return -1; }
        let headers = i64::from(failed_header) + i64::from(complete_header) + i64::from(batch_header);
        if headers > 1 { return -1; }
        if headers == 1 && !(starts_prefix && line_count >= 3) { return -1; }
        if batch_intro_ok && !batch_header { return -1; }
        if failed_header { 1 }
        else if complete_header { 2 }
        else if batch_header { if batch_intro_ok { 3 } else { 4 } }
        else { 0 }
    }
);
plan!(
    /// Mask: 1 hasGoal after line, 2 hasRole after line, 4 return true.
    lbm_delegation_complete_step(has_goal_before: bool, has_role_before: bool, line_goal: bool, line_role: bool, line_delimiter: bool, status_ok: bool) {
        let goal_after = has_goal_before || line_goal;
        if line_role && !goal_after { return -1; }
        let role_after = has_role_before || line_role;
        if line_delimiter && !role_after { return -1; }
        if status_ok && !line_delimiter { return -1; }
        i64::from(goal_after) | i64::from(role_after) << 1 | i64::from(status_ok) << 2
    }
);
plan!(
    /// Mask: 1 hasRole after line, 2 hasTaskHeader after line, 4 return true.
    lbm_delegation_batch_step(has_role_before: bool, has_task_before: bool, line_role: bool, line_error: bool, task_start: bool, status_suffix: bool) {
        let role_after = has_role_before || line_role;
        if line_error && !role_after { return -1; }
        if task_start && !(role_after && !line_error) { return -1; }
        let task_after = has_task_before || task_start;
        if status_suffix && !task_after { return -1; }
        i64::from(role_after)
            | i64::from(task_after) << 1
            | i64::from(line_error || status_suffix) << 2
    }
);
plan!(
    /// 0 false, 1 true. Delegation role line.
    lbm_delegation_role(starts_role: bool, model_valid: bool, batch: bool, duration_valid: bool) {
        if model_valid && !starts_role { return -1; }
        if duration_valid && !(model_valid && batch) { return -1; }
        i64::from(model_valid && (!batch || duration_valid))
    }
);
plan!(
    /// Phase 0 envelope start, phase 1 between literal, phase 2 end.
    /// Each phase: 0 false, 1 continue/true.
    lbm_envelope_phase(phase: i64, prefix_suffix_ok: bool, next_found: bool, next_valid: bool, field_valid: bool, cursor: i64, end: i64, allow_empty_last: bool, last_field_valid: bool) {
        if !(0..=2).contains(&phase) || cursor < 0 || end < 0 { return -1; }
        if field_valid && !next_valid { return -1; }
        if next_valid && !next_found { return -1; }
        match phase {
            0 => {
                if next_found || next_valid || field_valid || last_field_valid { return -1; }
                i64::from(prefix_suffix_ok)
            }
            1 => {
                if prefix_suffix_ok || last_field_valid { return -1; }
                i64::from(field_valid)
            }
            _ => {
                if prefix_suffix_ok || next_found || next_valid || field_valid { return -1; }
                let cursor_ok = if allow_empty_last { cursor <= end } else { cursor < end };
                if last_field_valid && !cursor_ok { return -1; }
                i64::from(cursor_ok && last_field_valid)
            }
        }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn routes() {
        assert_eq!(lbm_task_route(false, false, false, true, false, false, false), 1);
        assert_eq!(lbm_task_route(true, true, false, false, false, false, false), -1);
        assert_eq!(lbm_process_route(true, false, true, 2, true, false, false, true), 1);
        assert_eq!(lbm_process_route(true, true, true, 0, false, false, false, false), -1);
        assert_eq!(lbm_mcp(true, true, true, false, true), 1);
        assert_eq!(lbm_delivery(true, true, true), 1);
    }

    #[test]
    fn headers_and_delegation() {
        assert_eq!(lbm_completion_header(true, true, true, false, true, false, true), 1);
        assert_eq!(lbm_watch_header(true, true, true, true), 1);
        assert_eq!(lbm_heartbeat_header(true, true, true, true, true, true, true), 1);
        assert_eq!(lbm_delegation_kind(true, 3, false, false, true, false), 4);
        assert_eq!(lbm_delegation_kind(true, 2, true, false, false, false), -1);
        assert_eq!(lbm_delegation_complete_step(true, true, false, false, true, true), 7);
        assert_eq!(lbm_delegation_batch_step(false, false, true, true, false, false), 5);
        assert_eq!(lbm_delegation_role(true, true, true, false), 0);
        assert_eq!(lbm_envelope_phase(2, false, false, false, false, 5, 5, true, true), 1);
        assert_eq!(lbm_envelope_phase(2, false, false, false, false, 5, 5, false, true), -1);
    }
}
