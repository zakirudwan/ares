//! Stateful decision plans for `voice_live_engine.dart`.
//! Flag/code/count only: utterance/transcript/label text, delegation ids
//! and reason strings never cross; Dart compares state/speaker/reason
//! with guarded short-circuit and executes every side effect (timers,
//! notify, transport). Flags after an await are recomputed in Dart at
//! the original point. A plan of -1 declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}


plan!(
    /// Status mask: 1 isLive, 2 available, 4 startable (both).
    /// is_live/available are guarded by has_status.
    vle_status_mask(has_status: bool, is_live: bool, available: bool) {
        if (is_live || available) && !has_status { return -1; }
        i64::from(is_live) | i64::from(available) << 1
            | i64::from(is_live && available) << 2
    }
);
plan!(
    /// holdsMicrophone: 0/1. owner_holds is guarded by is_owner,
    /// active by !is_owner.
    vle_holds_mic(is_owner: bool, owner_holds: bool, active: bool) {
        if owner_holds && !is_owner { return -1; }
        if active && is_owner { return -1; }
        i64::from(owner_holds || active)
    }
);
plan!(
    /// engaged: 0/1. holds is guarded by !active, has_flight by
    /// !active && !holds (the getter is read once, in Dart).
    vle_engaged(active: bool, holds: bool, has_flight: bool) {
        if holds && active { return -1; }
        if has_flight && (active || holds) { return -1; }
        i64::from(active || holds || has_flight)
    }
);
plan!(
    /// reason: 0 null, 1 status.reason, 2 not-enabled string (chosen
    /// in Dart). available is guarded by has_status, has_reason by
    /// has_status && !available, is_live by available.
    vle_reason_plan(has_status: bool, available: bool, has_reason: bool, is_live: bool) {
        if available && !has_status { return -1; }
        if has_reason && (!has_status || available) { return -1; }
        if is_live && !available { return -1; }
        if has_reason { 1 } else if available && !is_live { 2 } else { 0 }
    }
);
plan!(
    /// Phase 0 (mark): 0 timer only (already speaking), 1 set speaking
    /// + notify + timer; audio_true must be false. Phase 1 (quiet-timer
    /// callback): 0 leaveSpeaking, 1 stay (audio still playing);
    /// state_speaking must be false. Other phases decline.
    vle_mark_quiet(phase: i64, state_speaking: bool, audio_true: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 && audio_true { return -1; }
        if phase == 1 && state_speaking { return -1; }
        if phase == 0 { i64::from(!state_speaking) } else { i64::from(audio_true) }
    }
);
plan!(
    /// leaveSpeaking: 0 return, 1 thinking (delegation held),
    /// 2 listening. active is guarded by !disposing && !stopped,
    /// state_speaking by active, has_delegation by state_speaking.
    vle_leave_speaking(disposing: bool, stopped: bool, active: bool, state_speaking: bool, has_delegation: bool) {
        if stopped && disposing { return -1; }
        if active && (disposing || stopped) { return -1; }
        if state_speaking && !active { return -1; }
        if has_delegation && !state_speaking { return -1; }
        if !state_speaking { 0 } else if has_delegation { 1 } else { 2 }
    }
);
plan!(
    /// Speaking change: 0 ignore, 1 on + notify, 2 on without notify
    /// (already speaking), 3 off -> leaveSpeaking. The audio flag is
    /// assigned in Dart only after a non-zero plan. active is guarded
    /// by !disposing && !stopped, state_speaking by active && speaking.
    vle_speaking_change(disposing: bool, stopped: bool, active: bool, speaking: bool, state_speaking: bool) {
        if stopped && disposing { return -1; }
        if active && (disposing || stopped) { return -1; }
        if state_speaking && (!active || !speaking) { return -1; }
        if !active { 0 } else if speaking { if state_speaking { 2 } else { 1 } } else { 3 }
    }
);
plan!(
    /// Account barrier: 0 ignore, 1 recapture epoch only, 2 recapture
    /// + stopNow. has_id is guarded by !disposing, is_current by
    /// has_id, engaged_or_nonidle by has_id && !is_current. Dart
    /// recaptures the epoch before reading the engaged flags, as the
    /// original does, then validates this plan before stopNow.
    vle_barrier_plan(disposing: bool, has_id: bool, is_current: bool, engaged_or_nonidle: bool) {
        if has_id && disposing { return -1; }
        if is_current && !has_id { return -1; }
        if engaged_or_nonidle && (!has_id || is_current) { return -1; }
        if !has_id || is_current { 0 } else if engaged_or_nonidle { 2 } else { 1 }
    }
);
plan!(
    /// Post-status-refresh: 0 keep and return the old status,
    /// 1 assign + notify. disposing is recomputed after the await.
    vle_refresh_post(disposing: bool) { i64::from(!disposing) }
);
plan!(
    /// start gate: 0 return false, 1 join the flight, 2 start new.
    /// disposing is guarded by !parked, has_flight by
    /// !parked && !disposing.
    vle_start_gate(parked: bool, disposing: bool, has_flight: bool) {
        if disposing && parked { return -1; }
        if has_flight && (parked || disposing) { return -1; }
        if parked || disposing { 0 } else if has_flight { 1 } else { 2 }
    }
);
plan!(
    /// Post-refresh start verdict: 0 false silently (disposing/stale
    /// epoch), 1 false + onError (not startable), 2 false (already
    /// active), 3 dial. epoch_eq is guarded by !disposing, startable
    /// by epoch_eq, active by startable.
    vle_start_post_refresh(disposing: bool, epoch_eq: bool, startable: bool, active: bool) {
        if epoch_eq && disposing { return -1; }
        if startable && !epoch_eq { return -1; }
        if active && !startable { return -1; }
        if !epoch_eq { 0 } else if !startable { 1 } else if active { 2 } else { 3 }
    }
);
plan!(
    /// Post-dial verdict: 0 false without close (torn down, never
    /// started), 1 false + forceClose cancelled, 2 true (listening,
    /// reset fields), 3 false (idle + notify only). stopped is
    /// guarded by !disposing, epoch_eq by !disposing && !stopped;
    /// all three are recomputed after the dial await.
    vle_start_post_dial(disposing: bool, stopped: bool, epoch_eq: bool, started: bool) {
        if stopped && disposing { return -1; }
        if epoch_eq && (disposing || stopped) { return -1; }
        if disposing || stopped || !epoch_eq {
            i64::from(started)
        } else if started { 2 } else { 3 }
    }
);
plan!(
    /// Mode 0 (stop): 0 return, 1 idle + unmute + notify. Mode 1
    /// (stopNow): 0 no notify, 1 notify only. disposing is recomputed
    /// after the close await; other modes decline.
    vle_stop_post(mode: i64, disposing: bool) {
        if !(0..=1).contains(&mode) { return -1; }
        i64::from(!disposing)
    }
);
plan!(
    /// speak pre-check: 0 ignore, 1 continue without reset, 2 reset
    /// spoken tracking then continue (reply changed). active is
    /// guarded by !disposing && !stopped, clean_empty by active,
    /// raw_nonempty by active && !clean_empty, starts_with_raw by
    /// raw_nonempty.
    vle_speak_pre(disposing: bool, stopped: bool, active: bool, clean_empty: bool, raw_nonempty: bool, starts_with_raw: bool) {
        if stopped && disposing { return -1; }
        if active && (disposing || stopped) { return -1; }
        if clean_empty && !active { return -1; }
        if raw_nonempty && (!active || clean_empty) { return -1; }
        if starts_with_raw && !raw_nonempty { return -1; }
        if !active || clean_empty { 0 }
        else if raw_nonempty && !starts_with_raw { 2 } else { 1 }
    }
);
plan!(
    /// speak send decision (counts only): 0 send nothing, 1 send
    /// substring(cursor) on flush, 2 send substring(cursor, cut)
    /// while streaming, where cut = boundary > cursor ? boundary+1 :
    /// cursor (computed in Dart). Flush sends iff len > cursor;
    /// streaming needs len >= 2 and cut > cursor. cursor > len is
    /// not a decline (the sanitizer can shrink; the original is
    /// silent). Negative counts, boundary < -1, a non -1 boundary on
    /// flush or short streaming text, and boundary > len-2 while
    /// streaming decline.
    vle_speak_send(flush: bool, sanitized_len: i64, cursor: i64, boundary: i64) {
        if sanitized_len < 0 || cursor < 0 || boundary < -1 { return -1; }
        if flush && boundary != -1 { return -1; }
        if !flush && sanitized_len < 2 && boundary != -1 { return -1; }
        if !flush && sanitized_len >= 2 && boundary > sanitized_len - 2 { return -1; }
        if flush {
            i64::from(sanitized_len > cursor)
        } else if sanitized_len < 2 {
            0
        } else {
            let cut = if boundary > cursor { boundary + 1 } else { cursor };
            if cut > cursor { 2 } else { 0 }
        }
    }
);
plan!(
    /// Mode 0 (think) / mode 1 (instruct): 0 ignore, 1 send. active
    /// is guarded by !disposing && !stopped, clean_empty by active,
    /// eq_last by mode 0 && active && !clean_empty.
    vle_feed_gate(mode: i64, disposing: bool, stopped: bool, active: bool, clean_empty: bool, eq_last: bool) {
        if stopped && disposing { return -1; }
        if !(0..=1).contains(&mode) { return -1; }
        if active && (disposing || stopped) { return -1; }
        if clean_empty && !active { return -1; }
        if eq_last && (mode == 1 || !active || clean_empty) { return -1; }
        i64::from(active && !clean_empty && !eq_last)
    }
);
plan!(
    /// settle: 0 ignore entirely (flushSpoken not called), 1 flush +
    /// cancel quiet timer, stay speaking (audio playing), 2 flush +
    /// cancel + listening + notify, 3 flush only. Dart flushes before
    /// reading audio/state flags, as the original branches after the
    /// flush; the field reset always follows codes 1-3. stopped is
    /// guarded by !disposing; audio/state flags by the gate.
    vle_settle_plan(disposing: bool, stopped: bool, audio_true: bool, state_speaking: bool, state_thinking: bool) {
        if stopped && disposing { return -1; }
        if (audio_true || state_speaking || state_thinking) && (disposing || stopped) {
            return -1;
        }
        if state_speaking && state_thinking { return -1; }
        if disposing || stopped { 0 }
        else if audio_true && state_speaking { 1 }
        else if state_thinking || state_speaking { 2 } else { 3 }
    }
);
plan!(
    /// Transcript fragment: 0 ignore, 1 assistant -> markSpeaking,
    /// 2 assistant silent, 3 user -> accumulate + settle timer.
    /// active is guarded by !disposing && !stopped, speaker_assistant
    /// by active, text_nonempty by speaker_assistant, speaker_user by
    /// active && !speaker_assistant.
    vle_transcript_plan(disposing: bool, stopped: bool, active: bool, speaker_assistant: bool, text_nonempty: bool, speaker_user: bool) {
        if stopped && disposing { return -1; }
        if active && (disposing || stopped) { return -1; }
        if speaker_assistant && !active { return -1; }
        if text_nonempty && !speaker_assistant { return -1; }
        if speaker_user && (!active || speaker_assistant) { return -1; }
        if !active { 0 }
        else if speaker_assistant { if text_nonempty { 1 } else { 2 } }
        else if speaker_user { 3 } else { 0 }
    }
);
plan!(
    /// Utterance settle-timer callback: 0 ignore, 1 silent (not a
    /// stop command), 2 stop() + onStopWord. The pending utterance is
    /// taken and cleared in Dart before this gate. active is guarded
    /// by !disposing && !stopped, epoch_eq by active, is_stop by
    /// epoch_eq.
    vle_utterance_timer(disposing: bool, stopped: bool, active: bool, epoch_eq: bool, is_stop: bool) {
        if stopped && disposing { return -1; }
        if active && (disposing || stopped) { return -1; }
        if epoch_eq && !active { return -1; }
        if is_stop && !epoch_eq { return -1; }
        if !epoch_eq { 0 } else if is_stop { 2 } else { 1 }
    }
);
plan!(
    /// Delegation: 0 ignore, 1 stop() + onStopWord + return,
    /// 2 accept (thinking, reset, notify, onDelegation). Dart clears
    /// the utterance timer before the stop check, as the original
    /// does. stopped is guarded by !disposing, utterance_nonempty by
    /// the gate, is_stop by utterance_nonempty.
    vle_delegation_plan(disposing: bool, stopped: bool, utterance_nonempty: bool, is_stop: bool) {
        if stopped && disposing { return -1; }
        if utterance_nonempty && (disposing || stopped) { return -1; }
        if is_stop && !utterance_nonempty { return -1; }
        if disposing || stopped { 0 } else if is_stop { 1 } else { 2 }
    }
);
plan!(
    /// Closed event: 0 ignore (disposing), 1 teardown + notify only
    /// (stopped here), 2 teardown + notify + onClosed. stopped_here
    /// is guarded by !disposing and read before teardown.
    vle_closed_plan(disposing: bool, stopped_here: bool) {
        if stopped_here && disposing { return -1; }
        if disposing { 0 } else if stopped_here { 1 } else { 2 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn status_mic_engaged_reason() {
        assert_eq!(vle_status_mask(true, true, true), 7);
        assert_eq!(vle_status_mask(true, true, false), 1);
        assert_eq!(vle_status_mask(false, false, false), 0);
        assert_eq!(vle_status_mask(false, true, false), -1);
        assert_eq!(vle_holds_mic(true, true, false), 1);
        assert_eq!(vle_holds_mic(false, false, true), 1);
        assert_eq!(vle_holds_mic(true, false, true), -1);
        assert_eq!(vle_engaged(false, false, true), 1);
        assert_eq!(vle_engaged(true, true, false), -1);
        assert_eq!(vle_reason_plan(true, false, true, false), 1);
        assert_eq!(vle_reason_plan(true, true, false, false), 2);
        assert_eq!(vle_reason_plan(true, true, false, true), 0);
        assert_eq!(vle_reason_plan(false, false, false, false), 0);
        assert_eq!(vle_reason_plan(true, true, true, false), -1);
    }

    #[test]
    fn speaking_and_barrier() {
        assert_eq!(vle_mark_quiet(0, false, false), 1);
        assert_eq!(vle_mark_quiet(0, true, false), 0);
        assert_eq!(vle_mark_quiet(1, false, true), 1);
        assert_eq!(vle_mark_quiet(1, false, false), 0);
        assert_eq!(vle_mark_quiet(2, false, false), -1);
        assert_eq!(vle_leave_speaking(false, false, true, true, true), 1);
        assert_eq!(vle_leave_speaking(false, false, true, true, false), 2);
        assert_eq!(vle_leave_speaking(false, false, true, false, false), 0);
        assert_eq!(vle_leave_speaking(true, false, true, false, false), -1);
        assert_eq!(vle_speaking_change(false, false, true, true, false), 1);
        assert_eq!(vle_speaking_change(false, false, true, true, true), 2);
        assert_eq!(vle_speaking_change(false, false, true, false, false), 3);
        assert_eq!(vle_speaking_change(false, true, false, true, false), 0);
        assert_eq!(vle_barrier_plan(false, true, false, true), 2);
        assert_eq!(vle_barrier_plan(false, true, false, false), 1);
        assert_eq!(vle_barrier_plan(false, true, true, false), 0);
        assert_eq!(vle_barrier_plan(true, true, false, false), -1);
    }

    #[test]
    fn start_stop() {
        assert_eq!(vle_refresh_post(false), 1);
        assert_eq!(vle_refresh_post(true), 0);
        assert_eq!(vle_start_gate(false, false, true), 1);
        assert_eq!(vle_start_gate(false, false, false), 2);
        assert_eq!(vle_start_gate(true, false, false), 0);
        assert_eq!(vle_start_gate(true, true, false), -1);
        assert_eq!(vle_start_post_refresh(false, true, true, false), 3);
        assert_eq!(vle_start_post_refresh(false, true, false, false), 1);
        assert_eq!(vle_start_post_refresh(false, true, true, true), 2);
        assert_eq!(vle_start_post_refresh(true, false, false, false), 0);
        assert_eq!(vle_start_post_dial(false, false, true, true), 2);
        assert_eq!(vle_start_post_dial(false, false, true, false), 3);
        assert_eq!(vle_start_post_dial(false, true, false, true), 1);
        assert_eq!(vle_start_post_dial(true, false, false, false), 0);
        assert_eq!(vle_stop_post(0, false), 1);
        assert_eq!(vle_stop_post(1, true), 0);
        assert_eq!(vle_stop_post(2, false), -1);
    }

    #[test]
    fn speak_feed_settle() {
        assert_eq!(vle_speak_pre(false, false, true, false, true, false), 2);
        assert_eq!(vle_speak_pre(false, false, true, false, true, true), 1);
        assert_eq!(vle_speak_pre(false, false, true, true, false, false), 0);
        assert_eq!(vle_speak_pre(false, false, false, true, false, false), -1);
        assert_eq!(vle_speak_send(true, 5, 3, -1), 1);
        assert_eq!(vle_speak_send(true, 3, 5, -1), 0);
        assert_eq!(vle_speak_send(false, 10, 0, 4), 2);
        assert_eq!(vle_speak_send(false, 10, 5, 4), 0);
        assert_eq!(vle_speak_send(false, 1, 0, -1), 0);
        assert_eq!(vle_speak_send(false, 10, 0, 9), -1);
        assert_eq!(vle_speak_send(true, 5, 0, 0), -1);
        assert_eq!(vle_feed_gate(0, false, false, true, false, false), 1);
        assert_eq!(vle_feed_gate(0, false, false, true, false, true), 0);
        assert_eq!(vle_feed_gate(1, false, false, true, false, true), -1);
        assert_eq!(vle_settle_plan(false, false, true, true, false), 1);
        assert_eq!(vle_settle_plan(false, false, false, false, true), 2);
        assert_eq!(vle_settle_plan(false, false, false, false, false), 3);
        assert_eq!(vle_settle_plan(true, false, false, false, false), 0);
        assert_eq!(vle_settle_plan(false, false, false, true, true), -1);
    }

    #[test]
    fn transcript_utterance_delegation_closed() {
        assert_eq!(vle_transcript_plan(false, false, true, true, true, false), 1);
        assert_eq!(vle_transcript_plan(false, false, true, true, false, false), 2);
        assert_eq!(vle_transcript_plan(false, false, true, false, false, true), 3);
        assert_eq!(vle_transcript_plan(false, false, true, false, false, false), 0);
        assert_eq!(vle_transcript_plan(false, false, true, true, false, true), -1);
        assert_eq!(vle_utterance_timer(false, false, true, true, true), 2);
        assert_eq!(vle_utterance_timer(false, false, true, true, false), 1);
        assert_eq!(vle_utterance_timer(false, false, true, false, false), 0);
        assert_eq!(vle_delegation_plan(false, false, true, true), 1);
        assert_eq!(vle_delegation_plan(false, false, false, false), 2);
        assert_eq!(vle_delegation_plan(true, false, false, false), 0);
        assert_eq!(vle_closed_plan(false, true), 1);
        assert_eq!(vle_closed_plan(false, false), 2);
        assert_eq!(vle_closed_plan(true, true), -1);
    }
}
