//! Hands-free conversation controller and gateway wake-word decisions.
//! Dart keeps objects, channels, timers, maps, streams and originals as
//! fallback. Only booleans/numbers/short ASCII codes cross: never
//! transcripts, reply text, session ids, profiles or audio samples.
//! String inputs that Dart trims/lowercases decline non-ASCII (-1) so
//! Unicode trim/lowercase semantics stay exact in the Dart fallback.

fn ascii_only(s: &str) -> bool {
    s.is_ascii()
}

/// Dart `trim()` on ASCII input removes exactly these characters.
fn dart_trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' '))
}

fn normalized_ascii(s: &str) -> Option<String> {
    if !ascii_only(s) {
        return None;
    }
    Some(dart_trim_ascii(s).to_ascii_lowercase())
}

// ---- Hands-free conversation controller ----

/// followupTimeout must be within [0, 30s]: 1 invalid, 0 ok.
/// Microseconds as f64 stay exact for any realistic Duration.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_start_timeout_code(followup_us: f64) -> i32 {
    i32::from(!(0.0..=30_000_000.0).contains(&followup_us))
}

/// Start gate before the authority callbacks: 1 may ask callbacks,
/// 0 refuse outright (callbacks must not run, as Dart short-circuit).
#[flutter_rust_bridge::frb(sync)]
pub fn hf_start_gate_code(
    disposed: bool,
    active: bool,
    starting: bool,
    cleanup_failed: bool,
) -> i32 {
    i32::from(!disposed && !active && !starting && !cleanup_failed)
}

/// isCurrent before the authority callback: 1 may ask it, 0 not current.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_is_current_code(disposed: bool, identical: bool, generation_eq: bool) -> i32 {
    i32::from(!disposed && identical && generation_eq)
}

/// _current before the authority callback: 1 may ask it (a false answer
/// revokes), 0 plainly not current with no revoke.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_current_code(authority_null: bool, generation_eq: bool, disposed: bool) -> i32 {
    i32::from(!authority_null && generation_eq && !disposed)
}

/// prepareAudio outcome: 0 return false, 1 fail audioBusy then return
/// false, 2 proceed. `current` is Dart's single _current() evaluation.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_prepare_code(prepared: bool, current: bool) -> i32 {
    if !prepared {
        return if current { 1 } else { 0 };
    }
    if current {
        2
    } else {
        0
    }
}

/// Permission request outcome: 0 return false, 1 mark permission setup
/// complete then return false, 2 fail permissionDenied, 3 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_permission_code(current: bool, granted: bool, disposed: bool) -> i32 {
    if !current {
        return if granted && !disposed { 1 } else { 0 };
    }
    if granted {
        3
    } else {
        2
    }
}

/// Capability failure in Dart order: 0 none, 1 permissionDenied,
/// 2 recognizerUnavailable, 3 assetMissing, 4 unsupportedAbi.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_capability_failure_code(
    record_granted: bool,
    stt_available: bool,
    wake_assets: bool,
    wake_abi: bool,
) -> i32 {
    if !record_granted {
        1
    } else if !stt_available {
        2
    } else if !wake_assets {
        3
    } else if !wake_abi {
        4
    } else {
        0
    }
}

/// Recognize state: HandsFreeState index (recording 2, followup 5).
#[flutter_rust_bridge::frb(sync)]
pub fn hf_recognize_state_code(followup: bool) -> i32 {
    if followup {
        5
    } else {
        2
    }
}

/// noSpeech timeout applies only to the followup purpose: 1 apply.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_no_speech_timeout_code(followup: bool) -> i32 {
    i32::from(followup)
}

/// Event gate: 1 accept (and advance seq), 0 drop. `current` is Dart's
/// first short-circuit evaluation.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_event_gate_code(
    current: bool,
    owner_match: bool,
    generation_match: bool,
    seq: i32,
    last_seq: i32,
) -> i32 {
    i32::from(current && owner_match && generation_match && seq > last_seq)
}

/// Error event addressed to session/arm/request fails: 1 fail.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_event_error_code(
    is_error: bool,
    op_session: bool,
    op_arm: bool,
    op_request: bool,
) -> i32 {
    i32::from(is_error && (op_session || op_arm || op_request))
}

/// Stopped session event revokes: 1 revoke.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_event_stopped_code(is_stopped: bool, op_session: bool) -> i32 {
    i32::from(is_stopped && op_session)
}

/// Event routing: 1 arm branch (listening), 2 request switch, 0 return.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_event_route_code(
    op_arm: bool,
    listening: bool,
    op_request: bool,
    request_null: bool,
) -> i32 {
    if op_arm && listening {
        1
    } else if !op_request || request_null {
        0
    } else {
        2
    }
}

/// Arm-branch event: 1 wakeArmed (ready), 2 wakeDetected (recognize),
/// 0 ignore.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_arm_event_code(wake_armed: bool, wake_detected: bool) -> i32 {
    if wake_armed {
        1
    } else if wake_detected {
        2
    } else {
        0
    }
}

/// recognitionReady: 0 already ready, 1 purpose mismatch fails,
/// 2 followup no-speech timer, 3 thirty-second finish timer.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_ready_code(
    ready: bool,
    purpose_match: bool,
    followup: bool,
    speech_started: bool,
) -> i32 {
    if ready {
        0
    } else if !purpose_match {
        1
    } else if followup && !speech_started {
        2
    } else {
        3
    }
}

/// speechStarted accepted once and not while finishing: 1 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_speech_started_code(speech_started: bool, finishing: bool) -> i32 {
    i32::from(!speech_started && !finishing)
}

/// Final speech result fills an empty native final: 1 store (Dart trims;
/// the transcript itself never crosses).
#[flutter_rust_bridge::frb(sync)]
pub fn hf_speech_result_code(is_final: bool, native_final_null: bool) -> i32 {
    i32::from(is_final && native_final_null)
}

/// recognitionEnded: 1 try submit (Dart then consumes the request id),
/// 2 re-arm, 3 fail recognizerAudio. Reason is a short ASCII code;
/// non-ASCII declines so Dart's exact set membership decides.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_recognition_ended_code(
    had_native_final: bool,
    reason: Option<String>,
    text_nonempty: bool,
) -> i32 {
    let reason = reason.as_deref();
    if let Some(r) = reason {
        if !ascii_only(r) {
            return -1;
        }
    }
    if had_native_final && reason == Some("final") && text_nonempty {
        1
    } else if matches!(reason, Some("final" | "empty" | "noSpeech" | "deadline")) {
        2
    } else {
        3
    }
}

/// _noSpeech / _finish request gate: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_request_gate_code(request_null: bool, finishing: bool) -> i32 {
    i32::from(!request_null && !finishing)
}

/// Finish deadline after native finish: 1 fail recognizerDeadline.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_finish_deadline_code(current: bool, request_same: bool) -> i32 {
    i32::from(current && request_same)
}

/// Submitted turn outcome: 0 speak the reply, 1 turnNeedsInput,
/// 2 turnUnknown, 3 turnFailed. Status is HandsFreeTurnStatus index
/// (completed 0, failed 1, interrupted 2, unknown 3, needsInput 4);
/// final-text presence is a Dart-trimmed boolean, never the text.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_submit_outcome_code(turn_id_match: bool, status: i32, final_text_nonempty: bool) -> i32 {
    if turn_id_match && status == 0 && final_text_nonempty {
        0
    } else if status == 4 {
        1
    } else if status == 3 {
        2
    } else {
        3
    }
}

/// Speech outcome: 0 proceed to echo guard, 1 ttsCanceled,
/// 2 ttsUnavailable, 3 ttsDeadline, 4 ttsError. Outcome is
/// HandsFreeSpeechOutcome index (completed 0, canceled 1,
/// unavailable 2, failed 3, deadline 4).
#[flutter_rust_bridge::frb(sync)]
pub fn hf_speech_outcome_code(outcome: i32) -> i32 {
    match outcome {
        0 => 0,
        1 => 1,
        2 => 2,
        4 => 3,
        _ => 4,
    }
}

/// After speech: 1 re-arm (zero followup timeout), 0 followup recognize.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_followup_code(followup_us: f64) -> i32 {
    i32::from(followup_us == 0.0)
}

/// _fail only while active: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_fail_code(active: bool) -> i32 {
    i32::from(active)
}

/// revoke only with a live authority generation: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_revoke_code(canceled_null: bool) -> i32 {
    i32::from(!canceled_null)
}

/// stop() clears a lingering error state to idle: 1 clear.
/// State is HandsFreeState index (error 6).
#[flutter_rust_bridge::frb(sync)]
pub fn hf_stop_state_code(state: i32) -> i32 {
    i32::from(state == 6)
}

/// dispose once: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_dispose_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// notify only while not disposed: 1 notify.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_notify_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

/// Platform stream error/done fails only with a live authority: 1 fail.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_stream_error_code(authority_null: bool) -> i32 {
    i32::from(!authority_null)
}

/// Echo guard timer completes only if not already completed: 1 complete.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_echo_code(completed: bool) -> i32 {
    i32::from(!completed)
}

/// Speech flight bookkeeping clears only its own flight: 1 clear.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_speech_flight_code(identical: bool) -> i32 {
    i32::from(identical)
}

/// Timer / flight error handlers act only while current: 1 act.
#[flutter_rust_bridge::frb(sync)]
pub fn hf_current_act_code(current: bool) -> i32 {
    i32::from(current)
}

// ---- Gateway wake word ----

/// Wake offered at all: 1 offered.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_offered_code(
    available: bool,
    enabled: bool,
    listening: bool,
    paused: bool,
    pending: bool,
) -> i32 {
    i32::from(available || enabled || listening || paused || pending)
}

/// usesClientMic: capture mode client/remote/external after Dart
/// trim+lowercase. Non-ASCII declines (-1).
#[flutter_rust_bridge::frb(sync)]
pub fn gw_uses_client_mic_code(capture: String) -> i32 {
    match normalized_ascii(&capture) {
        None => -1,
        Some(mode) => i32::from(matches!(mode.as_str(), "client" | "remote" | "external")),
    }
}

/// Capture preference: 1 auto, 2 client, 3 local, 0 invalid,
/// -1 decline non-ASCII (Dart trim/lowercase decides).
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_preference_code(mode: String) -> i32 {
    match normalized_ascii(&mode) {
        None => -1,
        Some(m) => match m.as_str() {
            "auto" => 1,
            "client" => 2,
            "local" => 3,
            _ => 0,
        },
    }
}

/// Refusal reason: 0 empty, 1 disabled, 2 disabled_for_surface,
/// 3 owned by named owner, 4 owned, 5 unavailable, 6 permission_denied,
/// 7 permission_required, 8 unknown (Dart shows the trimmed code).
/// Owner presence is a Dart-trimmed boolean; the name never crosses.
/// Non-ASCII reason declines (-1) for exact Dart trim.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_refusal_code(reason: Option<String>, owner_nonempty: bool) -> i32 {
    let Some(reason) = reason else {
        return 0;
    };
    if !ascii_only(&reason) {
        return -1;
    }
    match dart_trim_ascii(&reason) {
        "" => 0,
        "disabled" => 1,
        "disabled_for_surface" => 2,
        "owned" | "not_owner" => {
            if owner_nonempty {
                3
            } else {
                4
            }
        }
        "unavailable" => 5,
        "permission_denied" => 6,
        "permission_required" => 7,
        _ => 8,
    }
}

/// Notice source: 1 hint wins, 0 refusal reason decides.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_notice_code(hint_nonempty: bool) -> i32 {
    i32::from(hint_nonempty)
}

/// Downsample plan: [kind, value] where kind 0 = empty output,
/// 1 = passthrough with value = even length, 2 = resample with
/// value = output sample count. Declines ([-1]) when the window plan
/// would be absurdly large; Dart's original loop then decides.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_downsample_plan(input_rate: i32, byte_len: i32) -> Vec<i32> {
    if input_rate <= 0 || byte_len < 2 {
        return vec![0, 0];
    }
    if input_rate == 16000 {
        return vec![1, byte_len & !1];
    }
    let sample_count = byte_len / 2;
    let ratio = f64::from(input_rate) / 16000.0;
    let out = ((f64::from(sample_count) / ratio).floor()).max(1.0);
    if out > 1_000_000.0 {
        return vec![-1];
    }
    vec![2, out as i32]
}

/// Downsample averaging windows flattened [start, end, ...] with Dart's
/// exact f64 ratio/floor math. Declines ([-1]) on huge plans.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_downsample_windows(input_rate: i32, sample_count: i32) -> Vec<i32> {
    if input_rate <= 0 || sample_count <= 0 {
        return vec![-1];
    }
    let ratio = f64::from(input_rate) / 16000.0;
    let out = ((f64::from(sample_count) / ratio).floor()).max(1.0);
    if out > 1_000_000.0 {
        return vec![-1];
    }
    let out = out as i32;
    let mut windows = Vec::with_capacity((out as usize) * 2);
    for i in 0..out {
        let start = (f64::from(i) * ratio).floor() as i32;
        let end = ((f64::from(i + 1) * ratio).floor() as i32).min(sample_count);
        windows.push(start);
        windows.push(end);
    }
    windows
}

/// Downsample average: Dart `sum ~/ count` truncates toward zero, then
/// clamps to int16. Empty window averages 0. Sum crosses as f64 (exact
/// integer) so wide windows cannot overflow.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_downsample_avg_code(sum: f64, count: i32) -> i32 {
    if count <= 0 {
        return 0;
    }
    let avg = (sum / f64::from(count)).trunc();
    avg.clamp(-32768.0, 32767.0) as i32
}

/// Feeder chunk gate: 1 process, 0 drop.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_feeder_chunk_code(stopped: bool, failed: bool, raw_empty: bool) -> i32 {
    i32::from(!stopped && !failed && !raw_empty)
}

/// Odd-byte alignment plan: [prepend_held_byte, hold_last_byte,
/// usable_length]. Dart moves the actual bytes.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_odd_byte_plan(has_odd: bool, raw_len: i32) -> Vec<i32> {
    let aligned_len = raw_len + i32::from(has_odd);
    let hold = aligned_len % 2 != 0;
    vec![
        i32::from(has_odd),
        i32::from(hold),
        aligned_len - i32::from(hold),
    ]
}

/// Feeder frame plan: [frame_bytes, frame_count, remainder_offset].
/// Declines ([-1]) for non-positive frame length, where Dart's loop
/// semantics are pathological and stay in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_frame_plan(merged_len: i32, frame_length: i32) -> Vec<i32> {
    if frame_length <= 0 || merged_len < 0 {
        return vec![-1];
    }
    let frame_bytes = frame_length.saturating_mul(2);
    let count = merged_len / frame_bytes;
    vec![frame_bytes, count, count * frame_bytes]
}

/// Silence decision for one frame: 0 audible (reset + enqueue),
/// 1 silent (count and skip), 2 silent past threshold (fail).
/// Peak is Dart-computed; no audio samples cross.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_silence_code(peak: i32, silent_frames: i32, threshold: i32) -> i32 {
    if peak >= 32 {
        0
    } else if silent_frames + 1 >= threshold {
        2
    } else {
        1
    }
}

/// Enqueue plan: [proceed, drop_oldest_count] with the 24-frame cap.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_enqueue_plan(stopped: bool, failed: bool, queue_len: i32) -> Vec<i32> {
    if stopped || failed {
        return vec![0, 0];
    }
    let after = queue_len + 1;
    vec![1, (after - 24).max(0)]
}

/// Drain plan: [proceed, batch_count] with at most 4 frames per feed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_drain_plan(draining: bool, stopped: bool, failed: bool, queue_len: i32) -> Vec<i32> {
    if draining || stopped || failed || queue_len <= 0 {
        return vec![0, 0];
    }
    vec![1, queue_len.min(4)]
}

/// Drain finally re-drains when work remains: 1 re-drain.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_redrain_code(stopped: bool, failed: bool, queue_len: i32) -> i32 {
    i32::from(!stopped && !failed && queue_len > 0)
}

/// Feed result: 0 ignore (stopped/failed), 1 accepted (reset failures),
/// 2 refused (count), 3 refused past the consecutive cap (fail).
#[flutter_rust_bridge::frb(sync)]
pub fn gw_feed_result_code(
    stopped: bool,
    failed: bool,
    accepted: bool,
    failures: i32,
    max_failures: i32,
) -> i32 {
    if stopped || failed {
        0
    } else if accepted {
        1
    } else if failures + 1 >= max_failures {
        3
    } else {
        2
    }
}

/// Feeder active: 1 active.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_feeder_active_code(stopped: bool, failed: bool) -> i32 {
    i32::from(!stopped && !failed)
}

/// Feeder stop once: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_feeder_stop_code(stopped: bool) -> i32 {
    i32::from(!stopped)
}

/// Feeder fail / stall-arm / stream-done gate: 1 act.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_feeder_gate_code(stopped: bool, failed: bool) -> i32 {
    i32::from(!stopped && !failed)
}

/// Owner current: 1 current. Barrier result is Dart-evaluated with its
/// original short-circuit (false when disposed).
#[flutter_rust_bridge::frb(sync)]
pub fn gw_owner_code(disposed: bool, barrier_current: bool) -> i32 {
    i32::from(!disposed && barrier_current)
}

/// Should pause for background or voice activity: 1 pause.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_should_pause_code(foreground: bool, voice_active: bool) -> i32 {
    i32::from(!foreground || voice_active)
}

/// Trimmed optional text kept only when non-empty: 1 keep trimmed.
/// The text itself (session id, profile) never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_trimmed_keep_code(trimmed_null: bool, trimmed_empty: bool) -> i32 {
    i32::from(!trimmed_null && !trimmed_empty)
}

/// wake.detected plan: [use_fallback_phrase, profile_null,
/// start_new_session]. Phrase/profile text stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_detected_plan(
    phrase_empty: bool,
    profile_empty: bool,
    start_new_is_false: bool,
) -> Vec<i32> {
    vec![
        i32::from(phrase_empty),
        i32::from(profile_empty),
        i32::from(!start_new_is_false),
    ]
}

/// NextGen ready emission on a fresh connect: 1 emit.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_nextgen_ready_code(now_connected: bool, was_connected: bool, closed: bool) -> i32 {
    i32::from(now_connected && !was_connected && !closed)
}

/// NextGen connect wait capped at 20s: capped microseconds.
/// Dart's Duration comparison is exact at microsecond precision.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_connected_timeout_us(timeout_us: f64) -> f64 {
    timeout_us.min(20_000_000.0)
}

/// Device refresh outcome: 0 stale owner (return), 1 keep selection,
/// 2 clear selection no longer listed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_refresh_devices_code(
    owner_current: bool,
    selected_null: bool,
    selected_listed: bool,
) -> i32 {
    if !owner_current {
        0
    } else if !selected_null && !selected_listed {
        2
    } else {
        1
    }
}

/// Select device: 0 return, 1 select only, 2 select + restart capture.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_select_device_code(
    owner_current: bool,
    same_device: bool,
    listening: bool,
    uses_client_mic: bool,
    should_pause: bool,
) -> i32 {
    if !owner_current || same_device {
        0
    } else if listening && uses_client_mic && !should_pause {
        2
    } else {
        1
    }
}

/// Epoch/owner currency after an await: 1 still current.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_epoch_current_code(owner_current: bool, call_epoch: i32, epoch: i32) -> i32 {
    i32::from(owner_current && call_epoch == epoch)
}

/// Unserved-method detection: a present code decides (-32601), else the
/// Dart-lowercased message match decides. Message text never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_unserved_code(is_json_rpc: bool, has_code: bool, code: i32, message_match: bool) -> i32 {
    if !is_json_rpc {
        0
    } else if has_code {
        i32::from(code == -32601)
    } else {
        i32::from(message_match)
    }
}

/// Note-unserved gate: 1 apply the unserved state.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_note_unserved_code(unserved: bool, owner_current: bool, epoch_match: bool) -> i32 {
    i32::from(unserved && owner_current && epoch_match)
}

/// syncOnGatewayReady after status: 0 return, 1 pause state,
/// 2 listening + start client capture, 3 listening return,
/// 4 client-mic permission check first, 5 wake.start.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_sync_status_code(
    available: bool,
    enabled: bool,
    should_pause: bool,
    listening: bool,
    uses_client_mic: bool,
) -> i32 {
    if !available || !enabled {
        0
    } else if should_pause {
        1
    } else if listening {
        if uses_client_mic {
            2
        } else {
            3
        }
    } else if uses_client_mic {
        4
    } else {
        5
    }
}

/// Sync permission outcome: 0 stale (return), 1 permission_required
/// state, 2 wake.start.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_sync_permission_code(epoch_current: bool, permitted: bool) -> i32 {
    if !epoch_current {
        0
    } else if !permitted {
        1
    } else {
        2
    }
}

/// Toggle: 0 pending (return listening), 1 stopExplicit, 2 startExplicit.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_toggle_code(pending: bool, listening: bool, enabled: bool, paused: bool) -> i32 {
    if pending {
        0
    } else if listening || (enabled && paused) {
        1
    } else {
        2
    }
}

/// Explicit start gate: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_start_gate_code(owner_current: bool, pending: bool, offered: bool) -> i32 {
    i32::from(owner_current && !pending && offered)
}

/// Undo a persisted enable after mic refusal: 1 wake.stop persist.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_start_undo_code(
    armed: bool,
    started: bool,
    was_enabled: bool,
    epoch_current: bool,
) -> i32 {
    i32::from(!armed && started && !was_enabled && epoch_current)
}

/// Explicit start error: 0 stale (return false), 1 unserved state,
/// 2 cleaned-error state.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_start_error_code(epoch_current: bool, unserved: bool) -> i32 {
    if !epoch_current {
        0
    } else if unserved {
        1
    } else {
        2
    }
}

/// Stop result plan: [enabled, reason_null, notice_empty]. Enabled is
/// false either way in Dart (`disabledPersisted ? false : false`),
/// preserved exactly.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_stop_result_plan(stopped: bool, disabled_persisted: bool) -> Vec<i32> {
    let _ = disabled_persisted;
    vec![0, i32::from(stopped), i32::from(stopped)]
}

/// Capture configurable: 1 configurable. Canonical availability is
/// Dart-evaluated only under session authority (short-circuit).
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_configurable_code(session_authority: bool, canonical_available: bool) -> i32 {
    i32::from(!session_authority || canonical_available)
}

/// Set-capture gate after mode validation: 1 send config.set.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_set_capture_code(owner_current: bool, configurable: bool) -> i32 {
    i32::from(owner_current && configurable)
}

/// After capture preference change: 1 rearm, 0 refresh status.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_reconcile_code(listening: bool) -> i32 {
    i32::from(listening)
}

/// Foreground/voice input change gate: 1 apply + sync pause state.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_pause_input_code(current: bool, next: bool, disposed: bool) -> i32 {
    i32::from(current != next && !disposed)
}

/// Pause-state sync plan: [action, paused_by_self_next, set_paused_state]
/// where action 0 = nothing, 1 = pause, 2 = resume after pause,
/// 3 = clear barrier only.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_sync_pause_plan(
    owner_current: bool,
    should_pause: bool,
    listening: bool,
    enabled: bool,
    feeder_present: bool,
    paused_by_self: bool,
) -> Vec<i32> {
    if !owner_current {
        return vec![0, i32::from(paused_by_self), 0];
    }
    if should_pause {
        let was_active = listening || enabled || feeder_present || paused_by_self;
        if !was_active {
            return vec![0, i32::from(paused_by_self), 0];
        }
        let next_paused_by_self = listening || enabled || paused_by_self;
        return vec![
            1,
            i32::from(next_paused_by_self),
            i32::from(listening || enabled),
        ];
    }
    if paused_by_self {
        vec![2, 0, 0]
    } else {
        vec![3, 0, 0]
    }
}

/// Pause barrier RPC gate: 1 call wake.pause.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_pause_barrier_code(owner_current: bool, epoch_match: bool, connected: bool) -> i32 {
    i32::from(owner_current && epoch_match && connected)
}

/// Resume gate: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_resume_gate_code(owner_current: bool, should_pause: bool, connected: bool) -> i32 {
    i32::from(owner_current && !should_pause && connected)
}

/// Resume attempt currency: 1 continue the attempt.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_resume_attempt_code(epoch_current: bool, should_pause: bool) -> i32 {
    i32::from(epoch_current && !should_pause)
}

/// Resume status: 0 disabled/unavailable state + return,
/// 1 listening + client capture, 2 listening return, 3 wake.start.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_resume_status_code(
    enabled: bool,
    available: bool,
    listening: bool,
    uses_client_mic: bool,
) -> i32 {
    if !enabled || !available {
        0
    } else if listening {
        if uses_client_mic {
            1
        } else {
            2
        }
    } else {
        3
    }
}

/// Resume start refusal is terminal for owned/disabled/
/// disabled_for_surface/unavailable: 1 return without retry.
/// Exact match only (no trim/lowercase in Dart), so non-ASCII simply
/// does not match, exactly as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_resume_reason_code(reason: Option<String>) -> i32 {
    i32::from(matches!(
        reason.as_deref(),
        Some("owned" | "disabled" | "disabled_for_surface" | "unavailable")
    ))
}

/// Resume retry delay: 1 delay before the next attempt.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_resume_retry_code(attempt: i32, delay_us: f64) -> i32 {
    i32::from(attempt < 2 && delay_us > 0.0)
}

/// Status payload plan: [paused, phrase_keep_current,
/// provider_keep_current, capture_keep_current, surface_keep_current,
/// sample_rate_out, frame_length_out, notice_empty].
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gw_status_plan(
    should_pause: bool,
    enabled: bool,
    listening: bool,
    silent: bool,
    phrase_empty: bool,
    provider_null: bool,
    capture_null: bool,
    surface_null: bool,
    sample_rate: i32,
    frame_length: i32,
) -> Vec<i32> {
    vec![
        i32::from(should_pause && (enabled || listening)),
        i32::from(phrase_empty),
        i32::from(provider_null),
        i32::from(capture_null),
        i32::from(surface_null),
        if sample_rate > 0 { sample_rate } else { 16000 },
        frame_length.max(160),
        i32::from(listening && !silent),
    ]
}

/// Started payload plan: [listening, paused, phrase_keep_current,
/// provider_keep_current, owner_default_gui, sample_rate_out,
/// frame_length_out, pause_rpc].
#[flutter_rust_bridge::frb(sync)]
pub fn gw_started_plan(
    should_pause: bool,
    phrase_empty: bool,
    provider_null: bool,
    owner_null: bool,
    sample_rate: i32,
    frame_length: i32,
) -> Vec<i32> {
    vec![
        i32::from(!should_pause),
        i32::from(should_pause),
        i32::from(phrase_empty),
        i32::from(provider_null),
        i32::from(owner_null),
        if sample_rate > 0 { sample_rate } else { 16000 },
        frame_length.max(160),
        i32::from(should_pause),
    ]
}

/// Not-started payload plan: [available_false, owner_keep_current].
/// Only an `unavailable` refusal clears availability.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_not_started_plan(reason_unavailable: bool, owner_null: bool) -> Vec<i32> {
    vec![i32::from(reason_unavailable), i32::from(owner_null)]
}

/// Client capture permission stage: 0 stale (return),
/// 1 throw permission_denied, 2 throw permission_required,
/// 3 start the stream.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_permission_code(epoch_current: bool, permitted: bool, allow_prompt: bool) -> i32 {
    if !epoch_current {
        0
    } else if !permitted {
        if allow_prompt {
            1
        } else {
            2
        }
    } else {
        3
    }
}

/// Client capture session stage: 0 stop session + return, 1 run feeder.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_session_code(epoch_current: bool, should_pause: bool) -> i32 {
    i32::from(epoch_current && !should_pause)
}

/// Capture error state applies only while epoch-current: 1 apply.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_capture_error_code(epoch_current: bool) -> i32 {
    i32::from(epoch_current)
}

/// Gateway event: 0 ignore, 1 background pause, 2 foreground pause +
/// wake callback.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_detected_event_code(
    is_wake_detected: bool,
    owner_current: bool,
    foreground: bool,
) -> i32 {
    if !is_wake_detected || !owner_current {
        0
    } else if !foreground {
        1
    } else {
        2
    }
}

/// Dispose plan: [proceed, stop_rpc].
#[flutter_rust_bridge::frb(sync)]
pub fn gw_dispose_plan(disposed: bool, listening: bool, connected: bool) -> Vec<i32> {
    if disposed {
        return vec![0, 0];
    }
    vec![1, i32::from(listening && connected)]
}

/// Explicit stop / rearm owner gate: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_owner_gate_code(owner_current: bool, pending: bool) -> i32 {
    i32::from(owner_current && !pending)
}

/// Server input device numeric fields: [channels_present, rate_present].
#[flutter_rust_bridge::frb(sync)]
pub fn gw_server_device_plan(channels_is_num: bool, rate_is_num: bool) -> Vec<i32> {
    vec![i32::from(channels_is_num), i32::from(rate_is_num)]
}

/// Record session stop once: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn gw_record_stop_code(stopped: bool) -> i32 {
    i32::from(!stopped)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hands_free_decisions() {
        assert_eq!(hf_start_timeout_code(-1.0), 1);
        assert_eq!(hf_start_timeout_code(0.0), 0);
        assert_eq!(hf_start_timeout_code(30_000_000.0), 0);
        assert_eq!(hf_start_timeout_code(30_000_001.0), 1);
        assert_eq!(hf_start_gate_code(false, false, false, false), 1);
        assert_eq!(hf_start_gate_code(false, true, false, false), 0);
        assert_eq!(hf_is_current_code(false, true, true), 1);
        assert_eq!(hf_current_code(true, true, false), 0);
        assert_eq!(hf_prepare_code(false, true), 1);
        assert_eq!(hf_prepare_code(false, false), 0);
        assert_eq!(hf_prepare_code(true, false), 0);
        assert_eq!(hf_prepare_code(true, true), 2);
        assert_eq!(hf_permission_code(false, true, false), 1);
        assert_eq!(hf_permission_code(false, true, true), 0);
        assert_eq!(hf_permission_code(true, false, false), 2);
        assert_eq!(hf_permission_code(true, true, false), 3);
        assert_eq!(hf_capability_failure_code(false, false, false, false), 1);
        assert_eq!(hf_capability_failure_code(true, false, false, false), 2);
        assert_eq!(hf_capability_failure_code(true, true, false, false), 3);
        assert_eq!(hf_capability_failure_code(true, true, true, false), 4);
        assert_eq!(hf_capability_failure_code(true, true, true, true), 0);
        assert_eq!(hf_recognize_state_code(true), 5);
        assert_eq!(hf_recognize_state_code(false), 2);
        assert_eq!(hf_event_gate_code(true, true, true, 2, 1), 1);
        assert_eq!(hf_event_gate_code(true, true, true, 1, 1), 0);
        assert_eq!(hf_event_error_code(true, false, true, false), 1);
        assert_eq!(hf_event_stopped_code(true, false), 0);
        assert_eq!(hf_event_route_code(true, true, false, true), 1);
        assert_eq!(hf_event_route_code(false, false, false, false), 0);
        assert_eq!(hf_event_route_code(false, false, true, false), 2);
        assert_eq!(hf_arm_event_code(false, true), 2);
        assert_eq!(hf_ready_code(true, false, true, false), 0);
        assert_eq!(hf_ready_code(false, false, true, false), 1);
        assert_eq!(hf_ready_code(false, true, true, false), 2);
        assert_eq!(hf_ready_code(false, true, true, true), 3);
        assert_eq!(hf_speech_started_code(false, true), 0);
        assert_eq!(hf_speech_result_code(true, true), 1);
        assert_eq!(
            hf_recognition_ended_code(true, Some("final".into()), true),
            1
        );
        assert_eq!(
            hf_recognition_ended_code(true, Some("final".into()), false),
            2
        );
        assert_eq!(
            hf_recognition_ended_code(false, Some("noSpeech".into()), false),
            2
        );
        assert_eq!(
            hf_recognition_ended_code(false, Some("bogus".into()), false),
            3
        );
        assert_eq!(hf_recognition_ended_code(false, None, false), 3);
        assert_eq!(
            hf_recognition_ended_code(false, Some("finál".into()), false),
            -1
        );
        assert_eq!(hf_request_gate_code(false, false), 1);
        assert_eq!(hf_finish_deadline_code(true, false), 0);
        assert_eq!(hf_submit_outcome_code(true, 0, true), 0);
        assert_eq!(hf_submit_outcome_code(true, 4, true), 1);
        assert_eq!(hf_submit_outcome_code(false, 3, false), 2);
        assert_eq!(hf_submit_outcome_code(true, 0, false), 3);
        assert_eq!(hf_speech_outcome_code(0), 0);
        assert_eq!(hf_speech_outcome_code(1), 1);
        assert_eq!(hf_speech_outcome_code(2), 2);
        assert_eq!(hf_speech_outcome_code(4), 3);
        assert_eq!(hf_speech_outcome_code(3), 4);
        assert_eq!(hf_followup_code(0.0), 1);
        assert_eq!(hf_followup_code(1.0), 0);
        assert_eq!(hf_fail_code(false), 0);
        assert_eq!(hf_revoke_code(true), 0);
        assert_eq!(hf_stop_state_code(6), 1);
        assert_eq!(hf_dispose_code(true), 0);
        assert_eq!(hf_notify_code(false), 1);
        assert_eq!(hf_stream_error_code(false), 1);
        assert_eq!(hf_echo_code(false), 1);
        assert_eq!(hf_speech_flight_code(true), 1);
        assert_eq!(hf_current_act_code(true), 1);
        assert_eq!(hf_no_speech_timeout_code(true), 1);
    }

    #[test]
    fn gateway_wake_decisions() {
        assert_eq!(gw_offered_code(false, false, false, false, true), 1);
        assert_eq!(gw_offered_code(false, false, false, false, false), 0);
        assert_eq!(gw_uses_client_mic_code(" Client ".into()), 1);
        assert_eq!(gw_uses_client_mic_code("REMOTE".into()), 1);
        assert_eq!(gw_uses_client_mic_code("auto".into()), 0);
        assert_eq!(gw_uses_client_mic_code("clïent".into()), -1);
        assert_eq!(gw_capture_preference_code(" LOCAL ".into()), 3);
        assert_eq!(gw_capture_preference_code("bogus".into()), 0);
        assert_eq!(gw_capture_preference_code("autö".into()), -1);
        assert_eq!(gw_refusal_code(None, false), 0);
        assert_eq!(gw_refusal_code(Some("  ".into()), false), 0);
        assert_eq!(gw_refusal_code(Some(" owned ".into()), true), 3);
        assert_eq!(gw_refusal_code(Some("not_owner".into()), false), 4);
        assert_eq!(gw_refusal_code(Some("weird".into()), false), 8);
        assert_eq!(gw_refusal_code(Some("öwned".into()), false), -1);
        assert_eq!(gw_notice_code(true), 1);
        assert_eq!(gw_downsample_plan(0, 100), vec![0, 0]);
        assert_eq!(gw_downsample_plan(16000, 101), vec![1, 100]);
        assert_eq!(gw_downsample_plan(48000, 9600), vec![2, 1600]);
        assert_eq!(gw_downsample_plan(8000, 4), vec![2, 4]);
        assert_eq!(gw_downsample_windows(48000, 6), vec![0, 3, 3, 6]);
        assert_eq!(gw_downsample_windows(44100, 441), {
            let w = gw_downsample_windows(44100, 441);
            assert_eq!(w.len(), 320);
            w
        });
        assert_eq!(gw_downsample_avg_code(10.0, 3), 3);
        assert_eq!(gw_downsample_avg_code(-10.0, 3), -3);
        assert_eq!(gw_downsample_avg_code(5.0, 0), 0);
        assert_eq!(gw_downsample_avg_code(1e9, 1), 32767);
        assert_eq!(gw_feeder_chunk_code(false, false, true), 0);
        assert_eq!(gw_odd_byte_plan(true, 3), vec![1, 0, 4]);
        assert_eq!(gw_odd_byte_plan(false, 3), vec![0, 1, 2]);
        assert_eq!(gw_frame_plan(3000, 1280), vec![2560, 1, 2560]);
        assert_eq!(gw_frame_plan(3000, 0), vec![-1]);
        assert_eq!(gw_silence_code(31, 99, 100), 2);
        assert_eq!(gw_silence_code(31, 0, 100), 1);
        assert_eq!(gw_silence_code(32, 99, 100), 0);
        assert_eq!(gw_enqueue_plan(false, false, 24), vec![1, 1]);
        assert_eq!(gw_enqueue_plan(false, false, 3), vec![1, 0]);
        assert_eq!(gw_drain_plan(false, false, false, 9), vec![1, 4]);
        assert_eq!(gw_drain_plan(true, false, false, 9), vec![0, 0]);
        assert_eq!(gw_redrain_code(false, false, 1), 1);
        assert_eq!(gw_feed_result_code(false, false, true, 4, 5), 1);
        assert_eq!(gw_feed_result_code(false, false, false, 4, 5), 3);
        assert_eq!(gw_feed_result_code(false, false, false, 0, 5), 2);
        assert_eq!(gw_feed_result_code(true, false, false, 4, 5), 0);
        assert_eq!(gw_feeder_active_code(false, true), 0);
        assert_eq!(gw_feeder_stop_code(false), 1);
        assert_eq!(gw_feeder_gate_code(false, false), 1);
        assert_eq!(gw_owner_code(false, true), 1);
        assert_eq!(gw_should_pause_code(true, false), 0);
        assert_eq!(gw_trimmed_keep_code(false, false), 1);
        assert_eq!(gw_detected_plan(true, true, false), vec![1, 1, 1]);
        assert_eq!(gw_detected_plan(false, false, true), vec![0, 0, 0]);
        assert_eq!(gw_nextgen_ready_code(true, false, false), 1);
        assert_eq!(gw_connected_timeout_us(30_000_000.0), 20_000_000.0);
        assert_eq!(gw_connected_timeout_us(5.0), 5.0);
        assert_eq!(gw_refresh_devices_code(true, false, false), 2);
        assert_eq!(gw_select_device_code(true, false, true, true, false), 2);
        assert_eq!(gw_epoch_current_code(true, 3, 3), 1);
        assert_eq!(gw_unserved_code(true, true, -32601, false), 1);
        assert_eq!(gw_unserved_code(true, true, -1, true), 0);
        assert_eq!(gw_unserved_code(true, false, 0, true), 1);
        assert_eq!(gw_unserved_code(false, false, 0, true), 0);
        assert_eq!(gw_note_unserved_code(true, true, false), 0);
        assert_eq!(gw_sync_status_code(true, true, false, false, true), 4);
        assert_eq!(gw_sync_status_code(true, true, true, true, true), 1);
        assert_eq!(gw_sync_status_code(true, false, false, false, false), 0);
        assert_eq!(gw_sync_permission_code(true, false), 1);
        assert_eq!(gw_toggle_code(false, false, true, true), 1);
        assert_eq!(gw_toggle_code(true, true, true, true), 0);
        assert_eq!(gw_start_gate_code(true, false, true), 1);
        assert_eq!(gw_start_undo_code(false, true, false, true), 1);
        assert_eq!(gw_start_error_code(true, true), 1);
        assert_eq!(gw_stop_result_plan(true, false), vec![0, 1, 1]);
        assert_eq!(gw_stop_result_plan(false, true), vec![0, 0, 0]);
        assert_eq!(gw_capture_configurable_code(true, false), 0);
        assert_eq!(gw_set_capture_code(true, true), 1);
        assert_eq!(gw_capture_reconcile_code(true), 1);
        assert_eq!(gw_pause_input_code(true, false, false), 1);
        assert_eq!(
            gw_sync_pause_plan(true, true, true, false, false, false),
            vec![1, 1, 1]
        );
        assert_eq!(
            gw_sync_pause_plan(true, true, false, false, true, false),
            vec![1, 0, 0]
        );
        assert_eq!(
            gw_sync_pause_plan(true, true, false, false, false, false),
            vec![0, 0, 0]
        );
        assert_eq!(
            gw_sync_pause_plan(true, false, false, false, false, true),
            vec![2, 0, 0]
        );
        assert_eq!(gw_pause_barrier_code(true, true, true), 1);
        assert_eq!(gw_resume_gate_code(true, false, true), 1);
        assert_eq!(gw_resume_attempt_code(true, true), 0);
        assert_eq!(gw_resume_status_code(true, true, true, true), 1);
        assert_eq!(gw_resume_status_code(false, true, true, true), 0);
        assert_eq!(gw_resume_reason_code(Some("owned".into())), 1);
        assert_eq!(gw_resume_reason_code(Some("owned ".into())), 0);
        assert_eq!(gw_resume_retry_code(1, 1.0), 1);
        assert_eq!(gw_resume_retry_code(2, 1.0), 0);
        assert_eq!(
            gw_status_plan(true, true, false, false, true, true, false, true, 0, 10),
            vec![1, 1, 1, 0, 1, 16000, 160, 0]
        );
        assert_eq!(
            gw_started_plan(true, false, true, true, 48000, 1280),
            vec![0, 1, 0, 1, 1, 48000, 1280, 1]
        );
        assert_eq!(gw_not_started_plan(true, true), vec![1, 1]);
        assert_eq!(gw_capture_permission_code(true, false, true), 1);
        assert_eq!(gw_capture_permission_code(true, false, false), 2);
        assert_eq!(gw_capture_session_code(true, true), 0);
        assert_eq!(gw_capture_error_code(true), 1);
        assert_eq!(gw_detected_event_code(true, true, false), 1);
        assert_eq!(gw_detected_event_code(true, true, true), 2);
        assert_eq!(gw_dispose_plan(false, true, true), vec![1, 1]);
        assert_eq!(gw_dispose_plan(true, true, true), vec![0, 0]);
        assert_eq!(gw_owner_gate_code(true, false), 1);
        assert_eq!(gw_server_device_plan(true, false), vec![1, 0]);
        assert_eq!(gw_record_stop_code(false), 1);
    }
}
