//! Gateway-insight and session-model decisions. Dart keeps maps,
//! objects, all text/ids and originals as fallback; only
//! flags/codes/numbers cross. Dart computes text predicates (trim,
//! equality, set membership, UTF-16 length, control-char regex) and
//! number parsing (tryParse) itself. Decline is -1 / [-1] / [-2] for
//! an index/mode outside its range, an inexact number, or a flag
//! combination the Dart caller cannot produce.

const LIMIT: f64 = 9_007_199_254_740_992.0;

/// TTL ms: [1, ms], [0] none, [-1] decline inexact.
#[flutter_rust_bridge::frb(sync)]
pub fn notification_ttl_plan(is_num: bool, value: f64) -> Vec<i32> {
    if !is_num || !(value > 0.0) {
        return vec![0];
    }
    if !value.is_finite() || value.abs() > LIMIT {
        return vec![-1];
    }
    // Dart toInt truncates toward zero; ms fits Duration via f64 in Dart,
    // but the plan carries i32, so decline beyond it.
    let ms = value.trunc();
    if ms > i32::MAX as f64 {
        return vec![-1];
    }
    vec![1, ms as i32]
}

/// Subagent flags bitmask: 1 complete, 2 failed, 4 interrupted,
/// 8 succeeded. Phase index 4 is completed (Dart enum order
/// requested/running/thinking/tool/completed). Dart passes status
/// category flags (failed = failed|error, interrupted =
/// interrupted|cancelled, completed); succeeded needs the completed
/// phase with no status or a completed status. -1 decline: phase
/// outside 0..=4, status flags without a status, or two status
/// categories at once (one status string cannot be both).
#[flutter_rust_bridge::frb(sync)]
pub fn subagent_flags_code(
    phase: i32,
    has_status: bool,
    status_failed: bool,
    status_interrupted: bool,
    status_completed: bool,
) -> i32 {
    let categories =
        i32::from(status_failed) + i32::from(status_interrupted) + i32::from(status_completed);
    if !(0..=4).contains(&phase) || (!has_status && categories > 0) || categories > 1 {
        return -1;
    }
    let complete = phase == 4;
    let mut flags = i32::from(complete);
    if status_failed {
        flags |= 2;
    }
    if status_interrupted {
        flags |= 4;
    }
    if complete && (!has_status || status_completed) {
        flags |= 8;
    }
    flags
}

/// Opaque id: 1 valid, 0 invalid, -1 decline. Dart passes text
/// predicates: empty, trim_differs (trim() != value), dot_or_dotdot,
/// has_control ([\x00-\x1f\x7f] regex) and length in UTF-16 code
/// units (Dart length); over 512 is invalid, "a/b" is valid.
/// -1 decline: negative length, or a non-string carrying predicates.
#[flutter_rust_bridge::frb(sync)]
pub fn opaque_id_code(
    is_string: bool,
    empty: bool,
    trim_differs: bool,
    dot_or_dotdot: bool,
    has_control: bool,
    length: i32,
) -> i32 {
    if length < 0 || (!is_string && (empty || trim_differs || dot_or_dotdot || has_control || length != 0)) {
        return -1;
    }
    if !is_string {
        return 0;
    }
    let bad = empty || length > 512 || trim_differs || dot_or_dotdot || has_control;
    i32::from(!bad)
}

/// Subagent event: [terminal, phase, live], [-1] not a subagent
/// event, [-2] decline. Dart passes is_subagent_prefix (startsWith
/// "subagent."), is_complete_event, terminal_status (status is
/// in completed/failed/error/interrupted/cancelled),
/// is_live_event (thinking/text/tool only) and event_phase_code
/// (Dart switch: spawn_requested 0, thinking 2, tool 3, complete 4,
/// anything else 1, so an unknown subagent.* runs). Terminal beats
/// the event phase.
#[flutter_rust_bridge::frb(sync)]
pub fn subagent_event_plan(
    is_subagent_prefix: bool,
    is_complete_event: bool,
    terminal_status: bool,
    is_live_event: bool,
    event_phase_code: i32,
) -> Vec<i32> {
    if !(0..=4).contains(&event_phase_code)
        || (!is_subagent_prefix && (is_complete_event || is_live_event))
    {
        return vec![-2];
    }
    if !is_subagent_prefix {
        return vec![-1];
    }
    let terminal = is_complete_event || terminal_status;
    let phase = if terminal { 4 } else { event_phase_code };
    vec![i32::from(terminal), phase, i32::from(is_live_event)]
}

/// Untitled cron shell: 1 yes, 0 no. Dart passes source_is_cron,
/// preview_trim_empty and title_empty_or_untitled predicates.
#[flutter_rust_bridge::frb(sync)]
pub fn untitled_cron_code(
    source_is_cron: bool,
    known_count: bool,
    message_count: i32,
    has_preview: bool,
    preview_trim_empty: bool,
    title_empty_or_untitled: bool,
) -> i32 {
    i32::from(
        source_is_cron
            && known_count
            && message_count == 0
            && !has_preview
            && preview_trim_empty
            && title_empty_or_untitled,
    )
}

/// Session numeric readers. Kind: 0 other, 1 num, 2 string.
/// Mode: 0 asDouble, 1 asInt, 2 amount. Dart parses strings itself
/// (double.tryParse for modes 0/2, int.tryParse for mode 1) and
/// passes parsed_value/has_parsed; num carries a numeric value.
/// Returns [1, value], [0] amount-null, [-1] decline (mode/kind out
/// of range, has_parsed for a non-string, or an inexact asInt: a
/// non-finite or beyond-2^53 value Dart must read exactly itself).
#[flutter_rust_bridge::frb(sync)]
pub fn session_number_plan(
    mode: i32,
    kind: i32,
    num: f64,
    parsed_value: f64,
    has_parsed: bool,
) -> Vec<f64> {
    if !(0..=2).contains(&mode) || !(0..=2).contains(&kind) || (kind != 2 && has_parsed) {
        return vec![-1.0];
    }
    let parsed: Option<f64> = match kind {
        1 => Some(num),
        2 if has_parsed => Some(parsed_value),
        _ => None,
    };
    match mode {
        0 => vec![1.0, parsed.unwrap_or(0.0)],
        1 => match parsed {
            Some(v) if v.is_finite() && v.abs() <= LIMIT => vec![1.0, v.trunc()],
            Some(_) => vec![-1.0],
            None => vec![1.0, 0.0],
        },
        _ => match parsed {
            Some(v) if v.is_finite() && v >= 0.0 => vec![1.0, v],
            _ => vec![0.0],
        },
    }
}

/// Active verdict mirroring Session.fromJson liveness.
#[flutter_rust_bridge::frb(sync)]
pub fn session_active_code(
    ignore_is_active: bool,
    is_active_is_bool: bool,
    is_active: bool,
    ended_is_null: bool,
    now_seconds: f64,
    last_active: f64,
) -> i32 {
    if !ignore_is_active && is_active_is_bool {
        return i32::from(is_active);
    }
    i32::from(ended_is_null && (now_seconds - last_active) < 300.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn insight_decisions() {
        assert_eq!(notification_ttl_plan(true, 1500.9), vec![1, 1500]);
        // flags: phase, has_status, failed, interrupted, completed
        assert_eq!(subagent_flags_code(4, true, true, false, false), 1 | 2);
        assert_eq!(subagent_flags_code(4, false, false, false, false), 1 | 8);
        assert_eq!(subagent_flags_code(4, true, false, false, true), 1 | 8);
        assert_eq!(subagent_flags_code(1, true, false, true, false), 4);
        assert_eq!(subagent_flags_code(4, true, false, true, false), 1 | 4);
        assert_eq!(subagent_flags_code(5, false, false, false, false), -1);
        assert_eq!(subagent_flags_code(1, false, true, false, false), -1);
        assert_eq!(subagent_flags_code(1, true, true, true, false), -1);
        // opaque: is_string, empty, trim_differs, dot, control, length
        assert_eq!(opaque_id_code(true, false, true, false, false, 2), 0);
        assert_eq!(opaque_id_code(true, false, false, false, false, 3), 1);
        assert_eq!(opaque_id_code(true, false, false, false, false, 512), 1);
        assert_eq!(opaque_id_code(true, false, false, false, false, 513), 0);
        assert_eq!(opaque_id_code(true, true, false, false, false, 0), 0);
        assert_eq!(opaque_id_code(true, false, false, true, false, 1), 0);
        assert_eq!(opaque_id_code(true, false, false, false, true, 3), 0);
        assert_eq!(opaque_id_code(false, false, false, false, false, 0), 0);
        assert_eq!(opaque_id_code(false, true, false, false, false, 0), -1);
        assert_eq!(opaque_id_code(true, false, false, false, false, -1), -1);
        // event: prefix, complete, terminal_status, live, phase_code
        assert_eq!(subagent_event_plan(true, false, false, true, 3), vec![0, 3, 1]);
        assert_eq!(subagent_event_plan(true, false, false, false, 1), vec![0, 1, 0]);
        assert_eq!(subagent_event_plan(true, true, false, false, 4), vec![1, 4, 0]);
        // Terminal status beats a thinking phase; live stays as passed.
        assert_eq!(subagent_event_plan(true, false, true, true, 2), vec![1, 4, 1]);
        assert_eq!(subagent_event_plan(false, false, true, false, 1), vec![-1]);
        assert_eq!(subagent_event_plan(true, false, false, false, 5), vec![-2]);
        assert_eq!(subagent_event_plan(false, true, false, false, 4), vec![-2]);
    }
    #[test]
    fn session_decisions() {
        assert_eq!(untitled_cron_code(true, true, 0, false, true, true), 1);
        assert_eq!(untitled_cron_code(true, true, 0, true, true, true), 0);
        assert_eq!(untitled_cron_code(false, true, 0, false, true, true), 0);
        // number: mode, kind, num, parsed_value, has_parsed
        assert_eq!(session_number_plan(0, 2, 0.0, 2.5, true), vec![1.0, 2.5]);
        assert_eq!(session_number_plan(0, 2, 0.0, 0.0, false), vec![1.0, 0.0]);
        assert_eq!(session_number_plan(0, 1, f64::INFINITY, 0.0, false), vec![1.0, f64::INFINITY]);
        assert_eq!(session_number_plan(1, 1, 3.9, 0.0, false), vec![1.0, 3.0]);
        assert_eq!(session_number_plan(1, 2, 0.0, -7.0, true), vec![1.0, -7.0]);
        assert_eq!(session_number_plan(1, 2, 0.0, 0.0, false), vec![1.0, 0.0]);
        assert_eq!(session_number_plan(1, 1, f64::NAN, 0.0, false), vec![-1.0]);
        assert_eq!(session_number_plan(1, 1, LIMIT + 2.0, 0.0, false), vec![-1.0]);
        assert_eq!(session_number_plan(2, 1, -1.0, 0.0, false), vec![0.0]);
        assert_eq!(session_number_plan(2, 2, 0.0, 0.0, true), vec![1.0, 0.0]);
        assert_eq!(session_number_plan(2, 0, 0.0, 0.0, false), vec![0.0]);
        assert_eq!(session_number_plan(3, 1, 1.0, 0.0, false), vec![-1.0]);
        assert_eq!(session_number_plan(0, 3, 1.0, 0.0, false), vec![-1.0]);
        assert_eq!(session_number_plan(0, 1, 1.0, 1.0, true), vec![-1.0]);
        assert_eq!(session_active_code(false, false, false, true, 1000.0, 800.0), 1);
        assert_eq!(session_active_code(false, true, false, true, 1000.0, 999.0), 0);
    }
}
