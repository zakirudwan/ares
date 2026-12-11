//! Stateful decision plans for `client_direct_voice.dart`.
//! Flag/code/count only: provider keys, base URLs, wire/provider/model/
//! language/voice text, transcripts, identity hashes and timeout doubles
//! never cross; Dart computes equality/trim/contains flags with guarded
//! short-circuit and executes every side effect. A plan of -1 (impossible
//! flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}


plan!(
    /// 0 create new store, 1 reuse existing, 2 remove+close then create.
    /// identity_eq/current are guarded by has_existing (current also by
    /// identity_eq, matching the original short-circuit).
    cdv_store_reuse(has_existing: bool, identity_eq: bool, current: bool) {
        if (identity_eq || current) && !has_existing { return -1; }
        if current && !identity_eq { return -1; }
        if !has_existing { 0 } else if identity_eq && current { 1 } else { 2 }
    }
);
plan!(
    /// Post-await fetch verdict: 0 return null, 1 decode body. status_ok
    /// is guarded by current.
    cdv_fetch_post(current: bool, status_ok: bool) {
        if status_ok && !current { return -1; }
        i64::from(current && status_ok)
    }
);
plan!(
    /// Entry currency: 0 stale/closed, 1 current. barrier_current is
    /// guarded by !closed (isCurrent is not called once closed).
    cdv_entry_current(closed: bool, barrier_current: bool) {
        if barrier_current && closed { return -1; }
        i64::from(barrier_current)
    }
);
plan!(
    /// 0 no-op (already closed/disposed), 1 run the close/dispose order.
    cdv_close_gate(already_closed: bool) { i64::from(!already_closed) }
);
plan!(
    /// STT parse gate: 0 relay (null), 1 construct DirectSttConfig.
    /// Flags are a guarded chain is_map > mode_direct > wire_known >
    /// key/base emptiness; a child without its parent declines.
    cdv_parse_stt_gate(is_map: bool, mode_direct: bool, wire_known: bool, key_empty: bool, base_empty: bool) {
        if mode_direct && !is_map { return -1; }
        if wire_known && !mode_direct { return -1; }
        if (key_empty || base_empty) && !wire_known { return -1; }
        i64::from(wire_known && !key_empty && !base_empty)
    }
);
plan!(
    /// TTS parse gate: 0 relay (null), 1 construct DirectTtsConfig.
    /// Guarded chain as cdv_parse_stt_gate.
    cdv_parse_tts_gate(is_map: bool, mode_direct: bool, wire_known: bool, key_empty: bool, base_empty: bool) {
        if mode_direct && !is_map { return -1; }
        if wire_known && !mode_direct { return -1; }
        if (key_empty || base_empty) && !wire_known { return -1; }
        i64::from(wire_known && !key_empty && !base_empty)
    }
);
plan!(
    /// Config parse gate: 0 null, 1 parse stt+tts independently.
    /// ok_true is guarded by is_map.
    cdv_parse_config_gate(is_map: bool, ok_true: bool) {
        if ok_true && !is_map { return -1; }
        i64::from(ok_true)
    }
);
plan!(
    /// 0 null, 1 number.toDouble() in Dart. positive is guarded by
    /// has_number; NaN is not positive, Infinity is (Dart-side flags).
    cdv_positive_seconds(has_number: bool, positive: bool) {
        if positive && !has_number { return -1; }
        i64::from(positive)
    }
);
plan!(
    /// Mask: 1 collect phrases, 2 repeatPattern set. Children are
    /// guarded by filter_is_map.
    cdv_filter_mask(filter_is_map: bool, values_is_list: bool, repeat_nonempty: bool) {
        if (values_is_list || repeat_nonempty) && !filter_is_map { return -1; }
        i64::from(values_is_list) | i64::from(repeat_nonempty) << 1
    }
);
plan!(
    /// Lifecycle: 0 ignore, 1 clear(). At most one state flag may be set.
    cdv_lifecycle_clear(paused: bool, hidden: bool, detached: bool) {
        if i64::from(paused) + i64::from(hidden) + i64::from(detached) > 1 { return -1; }
        i64::from(paused || hidden || detached)
    }
);
plan!(
    /// configFor: 0 null (disposed), 1 cached (may itself be null: the
    /// relay verdict is cached), 2 pending flight, 3 start load.
    /// scope_eq/has_pending are guarded by !disposed, has_cached_at by
    /// scope_eq, fresh by has_cached_at, has_pending by !fresh (the
    /// pending local is read only after the cache check).
    cdv_config_for_gate(disposed: bool, scope_eq: bool, has_cached_at: bool, fresh: bool, has_pending: bool) {
        if scope_eq && disposed { return -1; }
        if has_cached_at && !scope_eq { return -1; }
        if fresh && !has_cached_at { return -1; }
        if has_pending && (disposed || !scope_eq || fresh) { return -1; }
        if disposed { 0 } else if fresh { 1 } else if has_pending { 2 } else { 3 }
    }
);
plan!(
    /// Post-fetch load verdict: 0 null without caching, 1 cache+return.
    /// scope_eq is guarded by !disposed and recomputed after the await.
    cdv_load_post(disposed: bool, scope_eq: bool) {
        if scope_eq && disposed { return -1; }
        i64::from(scope_eq)
    }
);
plan!(
    /// STT wire for URI/header: 0 openai-multipart (also the else branch
    /// for an unknown wire), 1 xai, 2 elevenlabs. wire_eleven is
    /// guarded by !wire_xai.
    cdv_stt_wire(wire_xai: bool, wire_eleven: bool) {
        if wire_xai && wire_eleven { return -1; }
        if wire_xai { 1 } else if wire_eleven { 2 } else { 0 }
    }
);
plan!(
    /// STT fields mask: 1 model/model_id field, 2 language/language_code
    /// field, 4 format=true (xai with language only). wire_code is the
    /// fields-branch code (0 openai, 1 xai, 2 else/elevenlabs-style),
    /// which differs from the URI code for an unknown wire, exactly as
    /// the original branches do. Out-of-range wire_code declines.
    cdv_stt_fields(wire_code: i64, has_model: bool, has_language: bool) {
        if !(0..=2).contains(&wire_code) { return -1; }
        i64::from(has_model) | i64::from(has_language) << 1
            | i64::from(wire_code == 1 && has_language) << 2
    }
);
plan!(
    /// Provider HTTP verdict: 0 throw, 1 continue (200 <= code < 300).
    /// A negative status code declines.
    cdv_http_ok(status_code: i64) {
        if status_code < 0 { return -1; }
        i64::from((200..300).contains(&status_code))
    }
);
plan!(
    /// Synthesize gate: 0 null, 1 continue. text_empty is guarded by
    /// has_tts (trim is not called when tts is null).
    cdv_synthesize_gate(has_tts: bool, text_empty: bool) {
        if text_empty && !has_tts { return -1; }
        i64::from(has_tts && !text_empty)
    }
);
plan!(
    /// TTS payload mask: 1 openai fields (extraBody/model/voice/input/
    /// response_format), 2 elevenlabs-style fields (text/model_id),
    /// 4 speed. has_speed is guarded by is_openai, speed_ne_one by
    /// has_speed.
    cdv_tts_payload_mask(is_openai: bool, has_speed: bool, speed_ne_one: bool) {
        if has_speed && !is_openai { return -1; }
        if speed_ne_one && !has_speed { return -1; }
        i64::from(is_openai) | i64::from(!is_openai) << 1 | i64::from(speed_ne_one) << 2
    }
);
plan!(
    /// Transcript pre-decode: 0 return empty, 1 return trimmed (openai
    /// plain text), 2 try jsonDecode. wire_openai is guarded by
    /// !trimmed_empty, starts_brace by wire_openai.
    cdv_transcript_pre(trimmed_empty: bool, wire_openai: bool, starts_brace: bool) {
        if wire_openai && trimmed_empty { return -1; }
        if starts_brace && !wire_openai { return -1; }
        if trimmed_empty { 0 } else if wire_openai && !starts_brace { 1 } else { 2 }
    }
);
plan!(
    /// Decoded transcript: 0 return empty, 1 return text.trim().
    /// text_is_string is guarded by is_map.
    cdv_transcript_decoded(is_map: bool, text_is_string: bool) {
        if text_is_string && !is_map { return -1; }
        i64::from(text_is_string)
    }
);
plan!(
    /// Silence hallucination: 0 false, 1 true, 2 test the repeat regex
    /// in Dart. phrase_contains is guarded by !cleaned_empty,
    /// has_pattern by !cleaned_empty && !phrase_contains.
    cdv_hallucination(cleaned_empty: bool, phrase_contains: bool, has_pattern: bool) {
        if phrase_contains && cleaned_empty { return -1; }
        if has_pattern && (cleaned_empty || phrase_contains) { return -1; }
        if cleaned_empty || phrase_contains { 1 } else if has_pattern { 2 } else { 0 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn store_fetch_entry_close() {
        assert_eq!(cdv_store_reuse(false, false, false), 0);
        assert_eq!(cdv_store_reuse(true, true, true), 1);
        assert_eq!(cdv_store_reuse(true, true, false), 2);
        assert_eq!(cdv_store_reuse(true, false, false), 2);
        assert_eq!(cdv_store_reuse(false, true, false), -1);
        assert_eq!(cdv_store_reuse(true, false, true), -1);
        assert_eq!(cdv_fetch_post(true, true), 1);
        assert_eq!(cdv_fetch_post(true, false), 0);
        assert_eq!(cdv_fetch_post(false, true), -1);
        assert_eq!(cdv_entry_current(false, true), 1);
        assert_eq!(cdv_entry_current(true, true), -1);
        assert_eq!(cdv_close_gate(false), 1);
        assert_eq!(cdv_close_gate(true), 0);
    }

    #[test]
    fn parse_gates() {
        assert_eq!(cdv_parse_stt_gate(true, true, true, false, false), 1);
        assert_eq!(cdv_parse_stt_gate(true, true, true, true, false), 0);
        assert_eq!(cdv_parse_stt_gate(true, false, false, false, false), 0);
        assert_eq!(cdv_parse_stt_gate(false, true, false, false, false), -1);
        assert_eq!(cdv_parse_tts_gate(true, true, false, false, false), 0);
        assert_eq!(cdv_parse_tts_gate(true, true, true, false, true), 0);
        assert_eq!(cdv_parse_tts_gate(true, true, true, false, false), 1);
        assert_eq!(cdv_parse_config_gate(true, true), 1);
        assert_eq!(cdv_parse_config_gate(false, true), -1);
        assert_eq!(cdv_positive_seconds(true, true), 1);
        assert_eq!(cdv_positive_seconds(true, false), 0);
        assert_eq!(cdv_positive_seconds(false, true), -1);
        assert_eq!(cdv_filter_mask(true, true, true), 3);
        assert_eq!(cdv_filter_mask(false, false, false), 0);
        assert_eq!(cdv_filter_mask(false, true, false), -1);
    }

    #[test]
    fn config_flow() {
        assert_eq!(cdv_lifecycle_clear(true, false, false), 1);
        assert_eq!(cdv_lifecycle_clear(false, false, false), 0);
        assert_eq!(cdv_lifecycle_clear(true, true, false), -1);
        assert_eq!(cdv_config_for_gate(true, false, false, false, false), 0);
        assert_eq!(cdv_config_for_gate(false, true, true, true, false), 1);
        assert_eq!(cdv_config_for_gate(false, true, false, false, true), 2);
        assert_eq!(cdv_config_for_gate(false, false, false, false, false), 3);
        assert_eq!(cdv_config_for_gate(false, true, true, false, false), 3);
        assert_eq!(cdv_config_for_gate(true, true, false, false, false), -1);
        assert_eq!(cdv_config_for_gate(false, true, true, true, true), -1);
        assert_eq!(cdv_load_post(false, true), 1);
        assert_eq!(cdv_load_post(false, false), 0);
        assert_eq!(cdv_load_post(true, true), -1);
    }

    #[test]
    fn wire_fields_http_tts() {
        assert_eq!(cdv_stt_wire(true, false), 1);
        assert_eq!(cdv_stt_wire(false, true), 2);
        assert_eq!(cdv_stt_wire(false, false), 0);
        assert_eq!(cdv_stt_wire(true, true), -1);
        assert_eq!(cdv_stt_fields(1, true, true), 7);
        assert_eq!(cdv_stt_fields(0, true, true), 3);
        assert_eq!(cdv_stt_fields(2, false, true), 2);
        assert_eq!(cdv_stt_fields(3, true, true), -1);
        assert_eq!(cdv_http_ok(200), 1);
        assert_eq!(cdv_http_ok(299), 1);
        assert_eq!(cdv_http_ok(300), 0);
        assert_eq!(cdv_http_ok(199), 0);
        assert_eq!(cdv_http_ok(-1), -1);
        assert_eq!(cdv_synthesize_gate(true, false), 1);
        assert_eq!(cdv_synthesize_gate(false, true), -1);
        assert_eq!(cdv_tts_payload_mask(true, true, true), 5);
        assert_eq!(cdv_tts_payload_mask(true, true, false), 1);
        assert_eq!(cdv_tts_payload_mask(false, false, false), 2);
        assert_eq!(cdv_tts_payload_mask(false, true, false), -1);
    }

    #[test]
    fn transcript_and_hallucination() {
        assert_eq!(cdv_transcript_pre(true, false, false), 0);
        assert_eq!(cdv_transcript_pre(false, true, false), 1);
        assert_eq!(cdv_transcript_pre(false, true, true), 2);
        assert_eq!(cdv_transcript_pre(false, false, false), 2);
        assert_eq!(cdv_transcript_pre(true, true, false), -1);
        assert_eq!(cdv_transcript_decoded(true, true), 1);
        assert_eq!(cdv_transcript_decoded(false, true), -1);
        assert_eq!(cdv_hallucination(true, false, false), 1);
        assert_eq!(cdv_hallucination(false, true, false), 1);
        assert_eq!(cdv_hallucination(false, false, true), 2);
        assert_eq!(cdv_hallucination(false, false, false), 0);
        assert_eq!(cdv_hallucination(false, true, true), -1);
    }
}
