//! Pure decisions from `gpt_live_conversation.dart`. Only flags, codes and counts
//! cross the bridge; text, ids, SDP and secrets stay in Dart.
//! CI rerun: shard 7 chunk passed locally (58/58).

/// Decision code for gl_is_live.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_is_live(mode_eq: bool) -> bool { mode_eq }

/// Decision code for gl_body_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_body_gate(is_map: bool, ok_true: bool) -> bool { is_map && ok_true }

/// Decision code for gl_mode_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_mode_source(mode_eq_live: bool) -> i64 { if mode_eq_live { 1 } else { 0 } }

/// Decision code for gl_available.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_available(is_true: bool) -> bool { is_true }

/// Decision code for gl_text_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_text_source(trim_empty: bool) -> i64 { if trim_empty { 0 } else { 1 } }

/// Decision code for gl_transport_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_transport_gate(is_map: bool) -> bool { is_map }

/// Decision code for gl_sdp_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_sdp_empty(trim_empty: bool) -> bool { trim_empty }

/// Decision code for gl_id_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_id_source(session_is_map: bool) -> i64 { if session_is_map { 1 } else { 0 } }

/// Decision code for gl_merge_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_merge_gate(turns_not_empty: bool, speaker_eq: bool) -> bool { turns_not_empty && speaker_eq }

/// Decision code for gl_last_user.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_last_user(speaker_eq_user: bool) -> bool { speaker_eq_user }

/// Decision code for gl_prompt_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_prompt_source(prompt_not_empty: bool) -> i64 { if prompt_not_empty { 1 } else { 0 } }

/// Decision code for gl_context_tail_start.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_context_tail_start(len: i64) -> i64 { if len > 400 { len - 400 } else { 0 } }

/// Decision code for gl_line_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_line_keep(ends_empty: bool) -> bool { !ends_empty }

/// Decision code for gl_window_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_window_empty(is_empty: bool) -> bool { is_empty }

/// Decision code for gl_window_floor.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_window_floor(last_end: i64, window_ms: i64) -> i64 { last_end - window_ms }

/// Decision code for gl_window_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_window_keep(end_ms: i64, floor: i64) -> bool { end_ms >= floor }

/// Decision code for gl_window_trim_start.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_window_trim_start(len: i64, max_fragments: i64) -> i64 { if len > max_fragments { len - max_fragments } else { 0 } }

/// Decision code for gl_chunk_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_chunk_gate(clean_empty: bool, len: i64, limit: i64) -> i64 { if clean_empty { 0 } else if len <= limit { 1 } else { 2 } }

/// Decision code for gl_sentence_long.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_sentence_long(len: i64, limit: i64) -> bool { len > limit }

/// Decision code for gl_flush_current.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_flush_current(current_not_empty: bool) -> bool { current_not_empty }

/// Decision code for gl_chunk_end.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_chunk_end(start: i64, limit: i64, len: i64) -> i64 { (start + limit).clamp(0, len) }

/// Decision code for gl_candidate_flush.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_candidate_flush(candidate_len: i64, limit: i64) -> bool { candidate_len > limit }

/// Decision code for gl_history_truncate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_history_truncate(len: i64, limit: i64) -> bool { len > limit }

/// Decision code for gl_history_skip.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_history_skip(text_empty: bool) -> bool { text_empty }

/// Decision code for gl_history_break.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_history_break(history_len: i64, max_messages: i64, budget: i64, text_len: i64) -> bool { history_len >= max_messages || budget - text_len < 0 }

/// Decision code for gl_history_content_type.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_history_content_type(role_eq_assistant: bool) -> i64 { if role_eq_assistant { 1 } else { 0 } }

/// Decision code for gl_http_ok.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_http_ok(status_code: i64) -> bool { status_code == 200 }

/// Decision code for gl_history_include.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_history_include(history_is_null: bool) -> bool { !history_is_null }

/// Decision code for gl_dispose_dashboard.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_dispose_dashboard(owns: bool) -> bool { owns }

/// Decision code for gl_holds_mic.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_holds_mic(mic_not_null: bool) -> bool { mic_not_null }

/// Decision code for gl_safe_notify.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_safe_notify(disposed: bool) -> bool { !disposed }

/// Decision code for gl_start_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_start_gate(disposed: bool, active: bool, starting: bool) -> bool { disposed || active || starting }

/// Decision code for gl_cancelled.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_cancelled(disposed: bool, run_differs: bool) -> bool { disposed || run_differs }

/// Decision code for gl_finish_predecessor.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_finish_predecessor(peer: bool, mic: bool, events: bool, finishing: bool) -> bool { peer || mic || events || finishing }

/// Decision code for gl_status_usable.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_status_usable(status_null: bool, is_live: bool, available: bool) -> bool { !status_null && is_live && available }

/// Decision code for gl_result_null.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_result_null(is_null: bool) -> bool { is_null }

/// Decision code for gl_probe_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_probe_gate(probing: bool, active: bool, identical_peer: bool) -> bool { probing || !active || !identical_peer }

/// Decision code for gl_report_keep.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_report_keep(type_eq: bool, kind_eq: bool) -> bool { type_eq && kind_eq }

/// Decision code for gl_level_replace.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_level_replace(level_null: bool, value_gt: bool) -> bool { level_null || value_gt }

/// Decision code for gl_quiet_next.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_quiet_next(loud: bool, quiet: i64) -> i64 { if loud { 0 } else { quiet + 1 } }

/// Decision code for gl_speaking.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_speaking(loud: bool, quiet: i64, hangover: i64) -> bool { loud || quiet < hangover }

/// Decision code for gl_speaking_changed.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_speaking_changed(speaking: bool, last: bool) -> bool { speaking != last }

/// Decision code for gl_ice_continue.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_ice_continue(cancelled: bool, complete: bool, before_deadline: bool) -> bool { !cancelled && !complete && before_deadline }

/// Decision code for gl_event_drop.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_event_drop(disposed: bool, close_armed: bool, type_eq_closed: bool) -> bool { disposed || (close_armed && !type_eq_closed) }

/// Decision code for gl_session_map.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_session_map(is_map: bool) -> bool { is_map }

/// Decision code for gl_speaker_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_speaker_source(input_eq: bool) -> i64 { if input_eq { 1 } else { 0 } }

/// Decision code for gl_transcript_trim_start.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_transcript_trim_start(len: i64) -> i64 { if len > 2000 { len - 1500 } else { 0 } }

/// Decision code for gl_delegation_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_delegation_gate(is_map: bool, id_not_null: bool) -> bool { is_map && id_not_null }

/// Decision code for gl_error_suppress.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_error_suppress(code_eq: bool) -> bool { code_eq }

/// Decision code for gl_error_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_error_source(is_map: bool) -> i64 { if is_map { 1 } else { 0 } }

/// Decision code for gl_usage_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_usage_source(is_map: bool) -> i64 { if is_map { 1 } else { 0 } }

/// Decision code for gl_send_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_send_gate(channel_null: bool, dead: bool) -> bool { channel_null || dead }

/// Decision code for gl_think_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_think_gate(clean_empty: bool) -> bool { clean_empty }

/// Decision code for gl_think_end.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_think_end(len: i64) -> i64 { len.clamp(0, 1400) }

/// Decision code for gl_instruct_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_instruct_gate(clean_empty: bool) -> bool { clean_empty }

/// Decision code for gl_instruct_end.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_instruct_end(len: i64, limit: i64) -> i64 { if len > limit { limit } else { len } }

/// Decision code for gl_mute_source.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_mute_source(muted: bool) -> i64 { if muted { 1 } else { 0 } }

/// Decision code for gl_close_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_close_gate(starting: bool, closed: bool, timer_armed: bool) -> i64 { if starting { 1 } else if closed || timer_armed { 2 } else { 0 } }

/// Decision code for gl_close_finish_now.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_close_finish_now(active: bool, sent: bool) -> bool { !active || !sent }

/// Decision code for gl_force_send.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_force_send(closed: bool, timer_armed: bool, active: bool) -> bool { !closed && !timer_armed && active }

/// Decision code for gl_finish_already.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_finish_already(closed: bool) -> bool { closed }

/// Decision code for gl_mic_clear.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_mic_clear(identical_mic: bool) -> bool { identical_mic }

/// Decision code for gl_dispose_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn gl_dispose_gate(disposed: bool) -> bool { disposed }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gates() {
        assert!(gl_body_gate(true, true));
        assert_eq!(gl_chunk_gate(false, 10, 5), 2);
        assert_eq!(gl_context_tail_start(500), 100);
        assert!(gl_history_break(24, 24, 100, 1));
    }
    #[test]
    fn speaking_and_close() {
        assert_eq!(gl_quiet_next(false, 1), 2);
        assert!(!gl_speaking(false, 2, 2));
        assert_eq!(gl_close_gate(false, true, false), 2);
        assert!(gl_force_send(false, false, true));
    }
}
