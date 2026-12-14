//! Bounded-apply decisions from
//! `lib/core/services/gateway_turn_coordinator.dart` and
//! `lib/core/services/gateway_turn_recovery.dart`, ported as pure
//! flag/code/count functions.
//!
//! No text, id, hash, frame, or payload crosses into Rust: Dart computes
//! equality, trim, regex/shape, type, and length flags on the original
//! values and only those flags (plus counts and indexes) cross. Rust
//! declines impossible flag combinations with `-1` (or a plan starting
//! `-1`); Dart validates every code before trusting it and falls back to
//! the original Dart expression on decline or native failure. The
//! reducer, journal construction, persistence, and observers stay Dart.

/// Dart `_stateBytesWithinCapability`: the retained event payload bytes fit
/// the turn budget, holding back the terminal-event reserve until a
/// terminal event is recorded.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_state_bytes_within_capability(
    event_payload_bytes: i32,
    terminal_event_recorded: bool,
    max_turn_bytes: i32,
    terminal_event_reserve_bytes: i32,
) -> bool {
    let allowed = if terminal_event_recorded {
        max_turn_bytes
    } else {
        max_turn_bytes - terminal_event_reserve_bytes
    };
    allowed >= 0 && event_payload_bytes <= allowed
}

/// Dart `_applyBoundedEvent` decision, after Dart has tentatively applied
/// the (pure, immutable) event: `0` = fail closed with
/// `protocolViolation` on the pre-apply state, `1` = return the applied
/// state. An oversized single event fails before acceptance is considered;
/// a duplicate/gap/terminal-rejected event (`seq != last_seq + 1`) or an
/// already fail-closed result is returned as applied; a newly accepted
/// event must keep total payload bytes within the (reserve-adjusted) turn
/// budget.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_bounded_event_outcome(
    payload_bytes: i32,
    seq: i32,
    last_seq: i32,
    next_event_payload_bytes: i32,
    next_terminal_event_recorded: bool,
    next_fail_closed: bool,
    max_event_bytes: i32,
    max_turn_bytes: i32,
    terminal_event_reserve_bytes: i32,
) -> i32 {
    if payload_bytes > max_event_bytes {
        return 0;
    }
    let newly_accepted = seq == last_seq + 1;
    if !newly_accepted || next_fail_closed {
        return 1;
    }
    if gateway_state_bytes_within_capability(
        next_event_payload_bytes,
        next_terminal_event_recorded,
        max_turn_bytes,
        terminal_event_reserve_bytes,
    ) {
        1
    } else {
        0
    }
}

/// Dart `_applyBoundedReconcilePage` snapshot guard. Dart sends whether a
/// snapshot exists and its assistant text UTF-8 byte length (`-1` when
/// there is no snapshot); the text itself stays Dart. `1` = apply,
/// `0` = fail closed, `-1` = impossible flags, Dart fallback decides.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_bounded_snapshot_ok(
    has_snapshot: bool,
    text_utf8_len: i32,
    max_turn_bytes: i32,
) -> i32 {
    if has_snapshot != (text_utf8_len >= 0) {
        return -1;
    }
    i32::from(has_snapshot && text_utf8_len <= max_turn_bytes)
}

/// Dart `_canonicalV4Uuid` shape flags, each computed by Dart only when
/// the length is 36 (guarded chain). `1` = canonical, `0` = not,
/// `-1` = impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_canonical_v4_uuid(
    len_is_36: bool,
    hyphens_ok: bool,
    hex_ok: bool,
    version_is_4: bool,
    variant_ok: bool,
) -> i32 {
    if !len_is_36 && (hyphens_ok || hex_ok || version_is_4 || variant_ok) {
        return -1;
    }
    i32::from(len_is_36 && hyphens_ok && hex_ok && version_is_4 && variant_ok)
}

/// Dart `_canonicalPersistedUuid` shape flags (guarded chain as above).
/// The nil UUID has hyphens and hex but version `0` and variant `0`, so
/// `is_nil` combined with a version/variant flag, or without
/// length/hyphens/hex, is impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_canonical_persisted_uuid(
    len_is_36: bool,
    hyphens_ok: bool,
    hex_ok: bool,
    version_1_to_8: bool,
    variant_ok: bool,
    is_nil: bool,
) -> i32 {
    if (!len_is_36 && (hyphens_ok || hex_ok || version_1_to_8 || variant_ok))
        || (is_nil && (!len_is_36 || !hyphens_ok || !hex_ok || version_1_to_8 || variant_ok))
    {
        return -1;
    }
    i32::from(len_is_36 && hyphens_ok && hex_ok && version_1_to_8 && variant_ok && !is_nil)
}

/// Dart `_ambiguousJsonRpcFailure`: message equality and reason set
/// membership are computed in Dart; only the two flags cross.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_ambiguous_failure(message_is_timeout: bool, reason_in_set: bool) -> bool {
    message_is_timeout || reason_in_set
}

/// Dart `_coordinatorCapabilitySupported`.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_capability_supported(
    supported: bool,
    max_turn_bytes: Option<i32>,
    terminal_reserve_bytes: Option<i32>,
) -> bool {
    supported
        && matches!((max_turn_bytes, terminal_reserve_bytes), (Some(m), Some(r)) if r <= m)
}

/// Dart coordinator `_boundedIdentity` flags. Dart computes non-empty,
/// UTF-16 length, Unicode trim equality, and the control-unit scan
/// (rejects below 32 and 127..=159). An empty value has length within
/// bounds, trims to itself, and has no control units, so any other flag
/// combination with `nonempty == false` is impossible.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_bounded_identity(
    nonempty: bool,
    len_le_256: bool,
    trim_eq: bool,
    no_control: bool,
) -> i32 {
    if !nonempty && (!len_le_256 || !trim_eq || !no_control) {
        return -1;
    }
    i32::from(nonempty && len_le_256 && trim_eq && no_control)
}

/// Dart coordinator `_lowerHexDigest` flags; `all_lower_hex` is computed
/// by Dart only when the length is 64 (guarded chain).
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_lower_hex_digest(len_is_64: bool, all_lower_hex: bool) -> i32 {
    if !len_is_64 && all_lower_hex {
        return -1;
    }
    i32::from(len_is_64 && all_lower_hex)
}

/// Dart `_validMediaType` flags. Dart computes non-empty, UTF-16 length,
/// Unicode trim equality, and the token/token shape. An empty value is
/// within length and trims to itself but has no valid shape.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_valid_media_type(
    nonempty: bool,
    len_le_256: bool,
    trim_eq: bool,
    shape_ok: bool,
) -> i32 {
    if (!nonempty && (!len_le_256 || !trim_eq || shape_ok)) || (shape_ok && !trim_eq) {
        return -1;
    }
    i32::from(nonempty && len_le_256 && trim_eq && shape_ok)
}

/// Guarded-chain consistency for the ready-frame flags: a nested flag may
/// only be set when every ancestor shape flag is set, because Dart only
/// reads nested fields through map-typed parents.
#[allow(clippy::too_many_arguments)]
fn ready_flags_consistent(
    params_ready: bool,
    payload_is_map: bool,
    has_protocol: bool,
    protocol_is_map: bool,
    protocol_name_is_string: bool,
    protocol_major_is_int: bool,
    has_capabilities: bool,
    capabilities_is_map: bool,
    capabilities_has_turn_recovery: bool,
    turn_recovery_is_map: bool,
) -> bool {
    (!payload_is_map || params_ready)
        && (!has_protocol || payload_is_map)
        && (!protocol_is_map || has_protocol)
        && (!protocol_name_is_string || protocol_is_map)
        && (!protocol_major_is_int || protocol_is_map)
        && (!has_capabilities || payload_is_map)
        && (!capabilities_is_map || has_capabilities)
        && (!capabilities_has_turn_recovery || capabilities_is_map)
        && (!turn_recovery_is_map || capabilities_has_turn_recovery)
}

/// Dart `_readyFailureAllowsLegacy`. Failure codes are Dart's explicit
/// switch over `GatewayTurnCapabilityFailure`: 0 none, 1 notGatewayReady,
/// 2 missingProtocol, 3 unsupportedProtocol, 4 missingCapability,
/// 5 unsupportedCapabilityVersion, 6 unsupportedCapability,
/// 7 unsafeShadowCapability, 8 automaticResubmitNotDisabled,
/// 9 invalidRetention, 10 invalidLimits. The frame stays Dart; only
/// shape flags cross. `-1` = unknown code or impossible flags.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_ready_failure_allows_legacy(
    failure_code: i32,
    params_ready: bool,
    payload_is_map: bool,
    has_protocol: bool,
    protocol_is_map: bool,
    protocol_name_is_string: bool,
    protocol_major_is_int: bool,
    has_capabilities: bool,
    capabilities_is_map: bool,
    capabilities_has_turn_recovery: bool,
    turn_recovery_is_map: bool,
) -> i32 {
    if !(0..=10).contains(&failure_code)
        || !ready_flags_consistent(
            params_ready,
            payload_is_map,
            has_protocol,
            protocol_is_map,
            protocol_name_is_string,
            protocol_major_is_int,
            has_capabilities,
            capabilities_is_map,
            capabilities_has_turn_recovery,
            turn_recovery_is_map,
        )
    {
        return -1;
    }
    if !params_ready || !payload_is_map {
        return 0;
    }
    i32::from(match failure_code {
        2 => !has_protocol,
        3 => protocol_is_map && protocol_name_is_string && protocol_major_is_int,
        4 => {
            protocol_is_map
                && (!has_capabilities
                    || (capabilities_is_map && !capabilities_has_turn_recovery))
        }
        5 => protocol_is_map && capabilities_is_map && turn_recovery_is_map,
        _ => false,
    })
}

/// Dart `_readyLacksRecoveryContractCleanly`, same failure codes and
/// guarded shape flags as above.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_ready_lacks_recovery_cleanly(
    failure_code: i32,
    params_ready: bool,
    payload_is_map: bool,
    has_protocol: bool,
    capabilities_is_map: bool,
    capabilities_has_turn_recovery: bool,
) -> i32 {
    if !(0..=10).contains(&failure_code) {
        return -1;
    }
    // The Dart original gates on the failure before reading the frame.
    if !matches!(failure_code, 2 | 4) {
        return 0;
    }
    if (payload_is_map && !params_ready)
        || (has_protocol && !payload_is_map)
        || (capabilities_is_map && !payload_is_map)
        || (capabilities_has_turn_recovery && !capabilities_is_map)
    {
        return -1;
    }
    if !params_ready || !payload_is_map {
        return 0;
    }
    i32::from(!has_protocol || (capabilities_is_map && !capabilities_has_turn_recovery))
}

/// Dart `_settleIfDone` decision (TurnCore slice): a fail-closed turn
/// settles, and so does a terminal turn with no required action.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_settle_decision(
    is_fail_closed: bool,
    is_terminal: bool,
    required_action_none: bool,
) -> bool {
    is_fail_closed || (is_terminal && required_action_none)
}

/// Dart `_settleState` tombstone eviction count: how many oldest keys to
/// drop so at most `max_tombstones` remain. Keys stay Dart. `-1` =
/// impossible counts (Dart fallback keeps the original failure surface
/// for a negative cap).
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_tombstone_evict_plan(count: i32, max_tombstones: i32) -> i32 {
    if count < 0 || max_tombstones < 0 {
        return -1;
    }
    (count - max_tombstones).max(0)
}

/// Dart `_clientTurnIdForTurnId` lookup plan. Dart computes raw-id type,
/// active-map membership, and the first settled-tombstone index whose
/// turn id equals the raw id (searched only when there is no active hit,
/// `-1` for none); ids stay Dart. Codes: `0` = no match, `1` = active
/// mapping, `2 + index` = that tombstone entry, `-1` = impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_client_turn_lookup_plan(
    raw_is_string: bool,
    has_active: bool,
    tombstone_match_index: i32,
) -> i32 {
    if tombstone_match_index < -1
        || (!raw_is_string && (has_active || tombstone_match_index >= 0))
        || (has_active && tombstone_match_index >= 0)
    {
        return -1;
    }
    if has_active {
        1
    } else if tombstone_match_index >= 0 {
        2 + tombstone_match_index
    } else {
        0
    }
}

/// Dart `_attachmentReceiptFromWire` validation flags. Dart computes type
/// checks and runs its identity/digest/media validators (guarded: an
/// `*_ok` flag is only set when the field is a string). Receipt fields
/// stay Dart. `1` = valid, `0` = invalid, `-1` = impossible flags.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_attachment_receipt_plan(
    attached_true: bool,
    has_forbidden_key: bool,
    attachment_id_is_string: bool,
    attachment_id_ok: bool,
    digest_is_string: bool,
    digest_ok: bool,
    byte_length_is_int: bool,
    byte_length_matches: bool,
    media_type_is_string: bool,
    media_type_ok: bool,
) -> i32 {
    if (attachment_id_ok && !attachment_id_is_string)
        || (digest_ok && !digest_is_string)
        || (byte_length_matches && !byte_length_is_int)
        || (media_type_ok && !media_type_is_string)
    {
        return -1;
    }
    i32::from(
        attached_true
            && !has_forbidden_key
            && attachment_id_ok
            && digest_ok
            && byte_length_matches
            && media_type_ok,
    )
}

/// Dart `_validatedAttachments` decision plan. Dart computes per-row kind,
/// staged identity, generation equality, and duplicate-id flags (ids stay
/// Dart) and sends capability limits with presence flags, because a
/// missing limit is where the Dart original dereferences and throws:
/// that case declines (`-1`) so Dart throws the original. Codes: `0` ok,
/// `1` unsupported capability, `2` invalid response, `3` aggregate limit,
/// `-1` decline (missing needed limit, ragged rows, or a first row
/// flagged duplicate, which cannot happen).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_validated_attachments_plan(
    supported: bool,
    has_max_attachments: bool,
    max_attachments: i32,
    has_max_image_bytes: bool,
    max_image_bytes: i32,
    has_max_file_bytes: bool,
    max_file_bytes: i32,
    has_max_registry_bytes: bool,
    max_registry_bytes: i32,
    row_is_image: Vec<bool>,
    row_byte_length: Vec<i32>,
    row_staged_identical: Vec<bool>,
    row_generation_matches: Vec<bool>,
    row_duplicate: Vec<bool>,
) -> i32 {
    let rows = row_is_image.len();
    if row_byte_length.len() != rows
        || row_staged_identical.len() != rows
        || row_generation_matches.len() != rows
        || row_duplicate.len() != rows
        || row_duplicate.first() == Some(&true)
    {
        return -1;
    }
    if rows == 0 {
        return 0;
    }
    if !supported {
        return 1;
    }
    if !has_max_attachments {
        return -1;
    }
    if rows as i64 > i64::from(max_attachments) {
        return 1;
    }
    let mut total: i64 = 0;
    for i in 0..rows {
        let (has_limit, limit) = if row_is_image[i] {
            (has_max_image_bytes, max_image_bytes)
        } else {
            (has_max_file_bytes, max_file_bytes)
        };
        if !has_limit {
            return -1;
        }
        if !row_staged_identical[i]
            || !row_generation_matches[i]
            || row_duplicate[i]
            || row_byte_length[i] > limit
        {
            return 2;
        }
        total += i64::from(row_byte_length[i]);
    }
    if !has_max_registry_bytes {
        return -1;
    }
    if total > i64::from(max_registry_bytes) {
        3
    } else {
        0
    }
}

/// Dart interrupt result validation flags. Dart computes id equality,
/// status membership, and the sequence comparison (guarded: match/compare
/// flags only set when the compared field exists). `1` = ok, `0` = not,
/// `-1` = impossible flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_interrupt_result_ok(
    automatic_resubmit_false: bool,
    client_matches: bool,
    has_turn_id: bool,
    turn_matches: bool,
    status_known: bool,
    last_seq_is_int: bool,
    last_seq_not_behind: bool,
) -> i32 {
    if (turn_matches && !has_turn_id) || (last_seq_not_behind && !last_seq_is_int) {
        return -1;
    }
    i32::from(
        automatic_resubmit_false
            && client_matches
            && (!has_turn_id || turn_matches)
            && status_known
            && last_seq_not_behind,
    )
}

/// Recovery status codes are Dart's explicit switch: 0 accepted,
/// 1 running, 2 waitingInput, 3 completed, 4 failed, 5 interrupted.
fn recovery_status_terminal(code: i32) -> Option<bool> {
    match code {
        0..=2 => Some(false),
        3..=5 => Some(true),
        _ => None,
    }
}

fn transition_allowed(from: i32, to: i32) -> Option<bool> {
    let from_terminal = recovery_status_terminal(from)?;
    recovery_status_terminal(to)?;
    if from == to {
        return Some(true);
    }
    if from_terminal {
        return Some(false);
    }
    Some(match from {
        0 => matches!(to, 1 | 4 | 5),
        1 => matches!(to, 2..=5),
        2 => matches!(to, 1 | 4 | 5),
        _ => false,
    })
}

/// Dart `_transitionAllowed` for recovery status codes. `1` = allowed,
/// `0` = not, `-1` = unknown code, Dart fallback decides.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_recovery_transition_allowed(from_code: i32, to_code: i32) -> i32 {
    match transition_allowed(from_code, to_code) {
        Some(allowed) => i32::from(allowed),
        None => -1,
    }
}

/// Dart `applyAck` decision plan. `status_code` is `-1` for no status.
/// Codes: 0 keep, 1 fail client mismatch, 2 fail turn mismatch, 3 fail
/// protocol, 4 ahead-reconcile, 5 fail invalid transition, 6 apply,
/// 7 apply completed-without-material, `-1` unknown status (mustahil dari enum Dart).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_recovery_ack_plan(
    has_failure: bool,
    client_matches: bool,
    turn_matches: bool,
    ack_last_seq: i64,
    last_seq: i64,
    status_code: i32,
    ack_status_code: i32,
    has_terminal_result: bool,
) -> i32 {
    if recovery_status_terminal(ack_status_code).is_none()
        || (status_code != -1 && recovery_status_terminal(status_code).is_none())
    {
        return -1;
    }
    if has_failure {
        return 0;
    }
    if !client_matches {
        return 1;
    }
    if !turn_matches {
        return 2;
    }
    if ack_last_seq < last_seq {
        return 3;
    }
    if ack_last_seq > last_seq {
        return 4;
    }
    if status_code != -1 && transition_allowed(status_code, ack_status_code) != Some(true) {
        return 5;
    }
    if ack_status_code == 3 && !has_terminal_result {
        7
    } else {
        6
    }
}

/// Dart `applyEvent` pre-accept decision plan. duplicate: 0 none, 1 same,
/// 2 conflict. Codes: 0 keep, 1 fail turn mismatch, 2 fail duplicate
/// conflict, 3 fail invalid transition, 4 gap-reconcile, 5 fail protocol,
/// 6 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_recovery_event_plan(
    has_failure: bool,
    turn_matches: bool,
    duplicate: i32,
    is_terminal: bool,
    seq: i64,
    last_seq: i64,
    payload_negative: bool,
) -> i32 {
    if has_failure {
        return 0;
    }
    if !turn_matches {
        return 1;
    }
    match duplicate {
        1 => return 0,
        2 => return 2,
        _ => {}
    }
    if is_terminal {
        return 3;
    }
    if seq <= last_seq {
        return 0;
    }
    if seq.checked_sub(1) != Some(last_seq) {
        return 4;
    }
    if payload_negative {
        return 5;
    }
    6
}

/// Dart `rehydrate` combination validity. `status_code` is `-1` for no
/// status, else a recovery status code. `1` = valid, `0` = not,
/// `-1` = unknown code, Dart fallback decides.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gateway_recovery_rehydrate_ok(
    canonical_client_id: bool,
    valid_turn_id: bool,
    has_turn_id: bool,
    status_code: i32,
    last_seq: i64,
    event_payload_bytes: i64,
    terminal_event_recorded: bool,
    has_terminal_result: bool,
    has_failure: bool,
    ack_uncertain: bool,
) -> i32 {
    let terminal = if status_code == -1 {
        None
    } else {
        match recovery_status_terminal(status_code) {
            Some(t) => Some(t),
            None => return -1,
        }
    };
    let has_status = status_code != -1;
    let is_terminal = terminal == Some(true);
    let structurally_valid = canonical_client_id
        && valid_turn_id
        && last_seq >= 0
        && event_payload_bytes >= 0
        && (!terminal_event_recorded || (is_terminal && has_turn_id && last_seq > 0))
        && (!has_terminal_result
            || (is_terminal && has_turn_id && last_seq > 0 && !has_failure))
        && (status_code != 3 || has_failure || has_terminal_result)
        && (has_turn_id || (!has_status && last_seq == 0))
        && (has_status || last_seq == 0)
        && (!has_failure || !ack_uncertain);
    let active_combination = has_failure
        || ((has_turn_id || ack_uncertain)
            && (has_status || ack_uncertain)
            && !(is_terminal && ack_uncertain));
    i32::from(structurally_valid && active_combination)
}

/// Dart `_terminalResultFromEvents` fold plan. Dart sorts a copy by seq
/// exactly as its fallback does and sends, per event in that order: type
/// code (0 message.start, 1 message.delta, 2 message.complete,
/// 3 turn.status, `-1` anything else), whether the payload text is a
/// string, and the index of the first event sharing its message id (id
/// equality stays Dart). The plan is
/// `[message_event_index, segment_event_index...]`: Dart concatenates
/// those events' payload texts in order. Empty plan = no terminal
/// result; `[-1]` = decline (unknown type, missing text where the Dart
/// original would cast, ragged rows, or an impossible first-index), so
/// Dart fallback keeps the original behavior including its throws.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_terminal_result_plan(
    type_codes: Vec<i32>,
    text_is_string: Vec<bool>,
    message_first_index: Vec<i32>,
) -> Vec<i32> {
    let rows = type_codes.len();
    if type_codes.len() != rows || text_is_string.len() != rows || message_first_index.len() != rows
    {
        return vec![-1];
    }
    for i in 0..rows {
        let first = message_first_index[i];
        if first < 0
            || first as usize > i
            || message_first_index[first as usize] != first
            || !(-1..=3).contains(&type_codes[i])
        {
            return vec![-1];
        }
    }
    let mut current_group: Option<i32> = None;
    let mut segments: Vec<i32> = Vec::new();
    for i in 0..rows {
        let group = message_first_index[i];
        match type_codes[i] {
            0 => {
                if current_group != Some(group) {
                    segments.clear();
                }
                current_group = Some(group);
            }
            1 => {
                if !text_is_string[i] {
                    return vec![-1];
                }
                if current_group != Some(group) {
                    current_group = Some(group);
                    segments.clear();
                }
                segments.push(i as i32);
            }
            2 => {
                if !text_is_string[i] {
                    return vec![-1];
                }
                current_group = Some(group);
                segments = vec![i as i32];
            }
            3 => {}
            _ => return vec![-1],
        }
    }
    match current_group {
        None => Vec::new(),
        Some(group) => {
            let mut plan = vec![group];
            plan.extend(segments);
            plan
        }
    }
}

// ---- gtr_: gateway_turn_recovery.dart stateful plans (flag/code only) ----
macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}
plan!(
    /// 0 throw ArgumentError, 1 create. Guarded: contains_zero only when
    /// the reference is valid, over_cap only when both earlier checks pass.
    gtr_terminal_create_gate(valid_reference: bool, contains_zero: bool, over_cap: bool) {
        if contains_zero && !valid_reference { return -1; }
        if over_cap && !(valid_reference && !contains_zero) { return -1; }
        i64::from(valid_reference && !contains_zero && !over_cap)
    }
);
plan!(
    /// 0 keep this, 1 copy with live observation.
    gtr_observe_live(has_failure: bool, same_message: bool) {
        i64::from(!has_failure && !same_message)
    }
);
plan!(
    /// 0 none, 1 reconcile, 2 stopFailClosed (failure wins).
    gtr_required_action(has_failure: bool, ack_uncertain: bool, reconcile_pending: bool) {
        if has_failure { 2 } else if ack_uncertain || reconcile_pending { 1 } else { 0 }
    }
);
plan!(
    /// 0 keep this, 1 mark ackUncertain (submission started / disconnected).
    gtr_mark_uncertain(has_failure: bool, is_terminal: bool) {
        i64::from(!has_failure && !is_terminal)
    }
);
plan!(
    /// 0 keep this, 1 release payloads.
    gtr_release_payloads(events_empty: bool, snapshot_null: bool) {
        i64::from(!(events_empty && snapshot_null))
    }
);
plan!(
    /// 0 keep next, 1 fail protocolViolation (completed, no material).
    gtr_event_tail(status_completed: bool, has_terminal_result: bool) {
        i64::from(status_completed && !has_terminal_result)
    }
);
plan!(
    /// Mask bit0: terminalEventRecorded after this event.
    gtr_event_recorded_mask(already_recorded: bool, type_turn_status: bool, event_status_terminal: bool) {
        if event_status_terminal && !type_turn_status { return -1; }
        i64::from(already_recorded || (type_turn_status && event_status_terminal))
    }
);
plan!(
    /// 0 keep this, 1 fail turnMismatch, 2 snapshot page, 3 events page.
    /// Guarded: turn_mismatch only without failure, snapshot only after both.
    gtr_reconcile_entry(has_failure: bool, turn_mismatch: bool, is_snapshot: bool) {
        if turn_mismatch && has_failure { return -1; }
        if is_snapshot && (has_failure || turn_mismatch) { return -1; }
        if has_failure { 0 } else if turn_mismatch { 1 } else if is_snapshot { 2 } else { 3 }
    }
);
plan!(
    /// 0 apply snapshot, 1 fail protocolViolation, 2 apply then fail
    /// protocolViolation (completed without material). Client mismatch is
    /// protocol, never clientTurnMismatch. Guarded flags in HEAD order.
    gtr_reconcile_snapshot(snapshot_null: bool, client_mismatch: bool, seq_regressed: bool, transition_blocked: bool, completed_no_material: bool) {
        let blocked = snapshot_null || client_mismatch || seq_regressed || transition_blocked;
        if completed_no_material && blocked { return -1; }
        if blocked { 1 } else if completed_no_material { 2 } else { 0 }
    }
);
plan!(
    /// 0 apply page status, 1 return failed next, 2 fail protocolViolation,
    /// 3 keep reconcilePending (hasMore), 4 fail invalidTransition,
    /// 5 apply then fail protocolViolation. HEAD order: hasMore is decided
    /// before the page lastSeq check. Guarded flags follow that order.
    gtr_reconcile_page_tail(has_failure: bool, next_seq_matches: bool, has_more: bool, page_seq_matches: bool, transition_blocked: bool, completed_no_material: bool) {
        if has_failure {
            if next_seq_matches || has_more || page_seq_matches || transition_blocked || completed_no_material { return -1; }
            return 1;
        }
        if !next_seq_matches {
            if has_more || page_seq_matches || transition_blocked || completed_no_material { return -1; }
            return 2;
        }
        if has_more {
            if page_seq_matches || transition_blocked || completed_no_material { return -1; }
            return 3;
        }
        if !page_seq_matches {
            if transition_blocked || completed_no_material { return -1; }
            return 2;
        }
        if transition_blocked {
            if completed_no_material { return -1; }
            return 4;
        }
        if completed_no_material { 5 } else { 0 }
    }
);
plan!(
    /// Reason codes follow GatewayTurnRecoveryFailure order; 0 throw
    /// ArgumentError, 1 fail with reason. Declines codes outside 0..=7.
    gtr_fail_reconcile_gate(reason_code: i64) {
        if !(0..=7).contains(&reason_code) { return -1; }
        i64::from(matches!(reason_code, 0 | 1 | 7))
    }
);
plan!(
    /// 0 keep this (already failed), 1 apply failure.
    gtr_fail_gate(has_failure: bool) { i64::from(!has_failure) }
);
plan!(
    /// Status codes 0..=5 (accepted..interrupted), decline outside.
    /// 0 blocked, 1 allowed: equal allowed, terminal-from blocked, else
    /// only a jump to terminal (regression to non-terminal blocked).
    gtr_snapshot_transition(from_code: i64, to_code: i64) {
        if !(0..=5).contains(&from_code) || !(0..=5).contains(&to_code) { return -1; }
        if from_code == to_code { return 1; }
        if from_code >= 3 { return 0; }
        i64::from(to_code >= 3)
    }
);
plan!(
    /// 0 reconcilePending false, 1 true. Null status counts as pending
    /// (status_terminal false) when there is no failure.
    gtr_rehydrate_pending(has_failure: bool, status_terminal: bool) {
        i64::from(!has_failure && !status_terminal)
    }
);
plan!(
    /// One segment step: 0 invalid, 1 valid. prev_index -1 is the start.
    gtr_terminal_segments_valid(prev_index: i64, index: i64, len: i64, type_ok: bool, text_is_string: bool) {
        if len < 0 || prev_index < -1 || index < 0 { return -1; }
        i64::from(index > prev_index && index < len && type_ok && text_is_string)
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn terminal_result_plan_matches_dart() {
        // start, delta, turn.status in Dart seq order, one message group.
        assert_eq!(
            gateway_terminal_result_plan(
                vec![0, 1, 3],
                vec![false, true, false],
                vec![0, 0, 0],
            ),
            vec![0, 1]
        );
        assert_eq!(
            gateway_terminal_result_plan(vec![], vec![], vec![]),
            Vec::<i32>::new()
        );
        // Unknown type declines to the Dart original.
        assert_eq!(
            gateway_terminal_result_plan(vec![-1], vec![false], vec![0]),
            vec![-1]
        );
        // Complete replaces accumulated deltas; a new message resets.
        assert_eq!(
            gateway_terminal_result_plan(
                vec![1, 1, 2, 1],
                vec![true, true, true, true],
                vec![0, 0, 0, 3],
            ),
            vec![3, 3]
        );
        // Delta without string text declines (Dart cast throws there).
        assert_eq!(
            gateway_terminal_result_plan(vec![1], vec![false], vec![0]),
            vec![-1]
        );
        // Impossible first-index declines.
        assert_eq!(
            gateway_terminal_result_plan(vec![0], vec![false], vec![1]),
            vec![-1]
        );
    }

    #[test]
    fn recovery_plans_match_dart() {
        assert_eq!(gateway_recovery_transition_allowed(0, 1), 1);
        assert_eq!(gateway_recovery_transition_allowed(0, 3), 0);
        assert_eq!(gateway_recovery_transition_allowed(3, 3), 1);
        assert_eq!(gateway_recovery_transition_allowed(9, 1), -1);
        assert_eq!(
            gateway_recovery_ack_plan(false, true, true, 5, 5, 1, 3, false),
            7
        );
        assert_eq!(
            gateway_recovery_ack_plan(false, true, true, 6, 5, -1, 1, false),
            4
        );
        assert_eq!(
            gateway_recovery_ack_plan(true, false, false, 0, 9, -1, 1, false),
            0
        );
        assert_eq!(gateway_recovery_event_plan(false, true, 0, false, 3, 1, false), 4);
        assert_eq!(gateway_recovery_event_plan(false, true, 1, true, 3, 1, false), 0);
        assert_eq!(gateway_recovery_event_plan(false, true, 0, false, 2, 1, true), 5);
        assert_eq!(
            gateway_recovery_rehydrate_ok(true, true, true, 1, 2, 0, false, false, false, false),
            1
        );
        assert_eq!(
            gateway_recovery_rehydrate_ok(true, true, false, -1, 0, 0, false, false, false, true),
            1
        );
        assert_eq!(
            gateway_recovery_rehydrate_ok(true, true, false, 1, 0, 0, false, false, false, false),
            0
        );
        assert_eq!(
            gateway_recovery_rehydrate_ok(true, true, true, 9, 2, 0, false, false, false, false),
            -1
        );
    }

    #[test]
    fn interrupt_result_ok_matches_dart() {
        assert_eq!(
            gateway_interrupt_result_ok(true, true, true, true, true, true, true),
            1
        );
        assert_eq!(
            gateway_interrupt_result_ok(true, true, false, false, true, true, false),
            0
        );
        assert_eq!(
            gateway_interrupt_result_ok(false, false, false, false, false, false, false),
            0
        );
        // Guarded flags set without their parent decline.
        assert_eq!(
            gateway_interrupt_result_ok(true, true, false, true, true, true, true),
            -1
        );
        assert_eq!(
            gateway_interrupt_result_ok(true, true, true, true, true, false, true),
            -1
        );
    }

    #[test]
    fn state_bytes_within_capability_matches_dart() {
        assert!(gateway_state_bytes_within_capability(80, false, 100, 20));
        assert!(!gateway_state_bytes_within_capability(81, false, 100, 20));
        assert!(gateway_state_bytes_within_capability(100, true, 100, 20));
        assert!(!gateway_state_bytes_within_capability(101, true, 100, 20));
        assert!(!gateway_state_bytes_within_capability(0, false, 10, 20));
    }

    #[test]
    fn bounded_event_outcome_matches_dart() {
        assert_eq!(
            gateway_bounded_event_outcome(101, 1, 0, 101, false, false, 100, 1000, 0),
            0
        );
        assert_eq!(
            gateway_bounded_event_outcome(50, 1, 0, 50, false, false, 100, 100, 20),
            1
        );
        assert_eq!(
            gateway_bounded_event_outcome(50, 2, 1, 81, false, false, 100, 100, 20),
            0
        );
        assert_eq!(
            gateway_bounded_event_outcome(50, 2, 1, 100, true, false, 100, 100, 20),
            1
        );
        assert_eq!(
            gateway_bounded_event_outcome(50, 1, 5, 999, false, false, 100, 100, 20),
            1
        );
        assert_eq!(
            gateway_bounded_event_outcome(50, 6, 5, 999, false, true, 100, 100, 20),
            1
        );
    }

    #[test]
    fn bounded_snapshot_ok_matches_dart() {
        assert_eq!(gateway_bounded_snapshot_ok(true, 4, 4), 1);
        assert_eq!(gateway_bounded_snapshot_ok(true, 3, 2), 0);
        assert_eq!(gateway_bounded_snapshot_ok(false, -1, 100), 0);
        assert_eq!(gateway_bounded_snapshot_ok(false, 0, 100), -1);
        assert_eq!(gateway_bounded_snapshot_ok(true, -1, 100), -1);
    }

    #[test]
    fn coordinator_validators_match_dart() {
        assert_eq!(gateway_canonical_v4_uuid(true, true, true, true, true), 1);
        assert_eq!(gateway_canonical_v4_uuid(true, true, true, false, true), 0);
        assert_eq!(gateway_canonical_v4_uuid(false, true, false, false, false), -1);
        assert_eq!(
            gateway_canonical_persisted_uuid(true, true, true, true, true, false),
            1
        );
        // Nil UUID: shape flags set, version/variant clear, is_nil set.
        assert_eq!(
            gateway_canonical_persisted_uuid(true, true, true, false, false, true),
            0
        );
        assert_eq!(
            gateway_canonical_persisted_uuid(true, true, true, true, true, true),
            -1
        );
        assert!(gateway_ambiguous_failure(true, false));
        assert!(gateway_ambiguous_failure(false, true));
        assert!(!gateway_ambiguous_failure(false, false));
        assert!(gateway_capability_supported(true, Some(100), Some(20)));
        assert!(!gateway_capability_supported(true, Some(100), None));
        assert_eq!(gateway_bounded_identity(true, true, true, true), 1);
        assert_eq!(gateway_bounded_identity(true, true, true, false), 0);
        assert_eq!(gateway_bounded_identity(false, true, true, true), 0);
        assert_eq!(gateway_bounded_identity(false, false, true, true), -1);
        assert_eq!(gateway_lower_hex_digest(true, true), 1);
        assert_eq!(gateway_lower_hex_digest(false, true), -1);
        assert_eq!(gateway_valid_media_type(true, true, true, true), 1);
        assert_eq!(gateway_valid_media_type(true, true, true, false), 0);
        assert_eq!(gateway_valid_media_type(false, true, true, false), 0);
        assert_eq!(gateway_valid_media_type(false, true, true, true), -1);
        // missingProtocol with a ready frame carrying no protocol key.
        assert_eq!(
            gateway_ready_failure_allows_legacy(
                2, true, true, false, false, false, false, false, false, false, false
            ),
            1
        );
        // missingCapability: protocol map present, no capabilities key.
        assert_eq!(
            gateway_ready_failure_allows_legacy(
                4, true, true, true, true, true, true, false, false, false, false
            ),
            1
        );
        assert_eq!(
            gateway_ready_failure_allows_legacy(
                0, true, true, false, false, false, false, false, false, false, false
            ),
            0
        );
        // Nested flag without its parent declines.
        assert_eq!(
            gateway_ready_failure_allows_legacy(
                2, true, true, false, true, false, false, false, false, false, false
            ),
            -1
        );
        assert_eq!(gateway_ready_lacks_recovery_cleanly(4, true, true, false, false, false), 1);
        assert_eq!(gateway_ready_lacks_recovery_cleanly(2, true, true, true, true, true), 0);
        assert_eq!(gateway_ready_lacks_recovery_cleanly(3, true, true, false, false, false), 0);
    }

    #[test]
    fn turn_core_plans_match_dart() {
        assert!(gateway_settle_decision(true, false, false));
        assert!(gateway_settle_decision(false, true, true));
        assert!(!gateway_settle_decision(false, true, false));
        assert!(!gateway_settle_decision(false, false, true));
        assert_eq!(gateway_tombstone_evict_plan(3, 2), 1);
        assert_eq!(gateway_tombstone_evict_plan(1, 2), 0);
        assert_eq!(gateway_tombstone_evict_plan(1, -1), -1);
        assert_eq!(gateway_client_turn_lookup_plan(true, true, -1), 1);
        assert_eq!(gateway_client_turn_lookup_plan(true, false, 0), 2);
        assert_eq!(gateway_client_turn_lookup_plan(false, false, -1), 0);
        assert_eq!(gateway_client_turn_lookup_plan(true, true, 0), -1);
        assert_eq!(
            gateway_attachment_receipt_plan(
                true, false, true, true, true, true, true, true, true, true
            ),
            1
        );
        assert_eq!(
            gateway_attachment_receipt_plan(
                true, true, false, false, false, false, false, false, false, false
            ),
            0
        );
        assert_eq!(
            gateway_attachment_receipt_plan(
                false, false, false, false, false, false, false, false, false, false
            ),
            0
        );
        assert_eq!(
            gateway_attachment_receipt_plan(
                true, false, false, true, true, true, true, true, true, true
            ),
            -1
        );
        let plan = |rows: Vec<(bool, i32, bool, bool, bool)>| {
            gateway_validated_attachments_plan(
                true,
                true,
                4,
                true,
                20,
                true,
                20,
                true,
                15,
                rows.iter().map(|r| r.0).collect(),
                rows.iter().map(|r| r.1).collect(),
                rows.iter().map(|r| r.2).collect(),
                rows.iter().map(|r| r.3).collect(),
                rows.iter().map(|r| r.4).collect(),
            )
        };
        assert_eq!(plan(vec![(true, 10, true, true, false)]), 0);
        assert_eq!(
            plan(vec![
                (false, 1, true, true, false),
                (false, 1, true, true, true)
            ]),
            2
        );
        assert_eq!(
            plan(vec![
                (false, 10, true, true, false),
                (false, 10, true, true, false)
            ]),
            3
        );
        assert_eq!(plan(vec![]), 0);
        // Missing needed limit declines so Dart dereferences as before.
        assert_eq!(
            gateway_validated_attachments_plan(
                true,
                true,
                4,
                false,
                0,
                true,
                20,
                true,
                15,
                vec![true],
                vec![1],
                vec![true],
                vec![true],
                vec![false],
            ),
            -1
        );
        // Unsupported short-circuits before any limit is needed.
        assert_eq!(
            gateway_validated_attachments_plan(
                false,
                false,
                0,
                false,
                0,
                false,
                0,
                false,
                0,
                vec![true],
                vec![1],
                vec![true],
                vec![true],
                vec![false],
            ),
            1
        );
    }
}
#[cfg(test)]
mod tests_gtr {
    use super::*;
    fn b(m: u32, i: u32) -> bool { m >> i & 1 == 1 }
    #[test]
    fn gtr_truth_tables() {
        for m in 0..8u32 {
            let (a, c, d) = (b(m, 0), b(m, 1), b(m, 2));
            let exp = if (c && !a) || (d && !(a && !c)) { -1 } else { i64::from(a && !c && !d) };
            assert_eq!(gtr_terminal_create_gate(a, c, d), exp, "{m}");
            assert_eq!(gtr_required_action(a, c, d), if a { 2 } else if c || d { 1 } else { 0 });
            assert_eq!(gtr_event_recorded_mask(a, c, d), if d && !c { -1 } else { i64::from(a || (c && d)) });
            assert_eq!(gtr_reconcile_entry(a, c, d), if (c && a) || (d && (a || c)) { -1 } else if a { 0 } else if c { 1 } else if d { 2 } else { 3 });
        }
        for m in 0..4u32 {
            let (a, c) = (b(m, 0), b(m, 1));
            assert_eq!(gtr_observe_live(a, c), i64::from(!a && !c));
            assert_eq!(gtr_mark_uncertain(a, c), i64::from(!a && !c));
            assert_eq!(gtr_release_payloads(a, c), i64::from(!(a && c)));
            assert_eq!(gtr_event_tail(a, c), i64::from(a && !c));
            assert_eq!(gtr_rehydrate_pending(a, c), i64::from(!a && !c));
        }
        for m in 0..32u32 {
            let v: Vec<bool> = (0..5).map(|i| b(m, i)).collect();
            let blocked = v[..4].iter().any(|x| *x);
            let exp = if v[4] && blocked { -1 } else if blocked { 1 } else if v[4] { 2 } else { 0 };
            assert_eq!(gtr_reconcile_snapshot(v[0], v[1], v[2], v[3], v[4]), exp, "{m}");
        }
        for m in 0..64u32 {
            let v: Vec<bool> = (0..6).map(|i| b(m, i)).collect();
            // Guarded encoding: later flags only set when HEAD reaches them.
            let reached = [!v[0], !v[0] && v[1], !v[0] && v[1] && !v[2], !v[0] && v[1] && !v[2] && v[3], !v[0] && v[1] && !v[2] && v[3] && !v[4]];
            let impossible = (1..6).any(|i| v[i] && !reached[i - 1] && !(i == 1 && v[0]));
            let got = gtr_reconcile_page_tail(v[0], v[1], v[2], v[3], v[4], v[5]);
            if impossible && !(v[0] && !v[1] && v[2..].iter().all(|x| !x)) {
                // any set flag past the deciding branch declines
                let decided_early = v[0] || !v[1] || v[2] || !v[3] || v[4];
                if decided_early { assert_eq!(got, -1, "{m}"); continue; }
            }
            let exp = if v[0] { 1 } else if !v[1] { 2 } else if v[2] { 3 } else if !v[3] { 2 } else if v[4] { 4 } else if v[5] { 5 } else { 0 };
            if got != -1 { assert_eq!(got, exp, "{m}"); }
        }
        assert_eq!(gtr_reconcile_page_tail(false, true, true, false, false, false), 3);
        assert_eq!(gtr_reconcile_page_tail(false, true, false, true, false, true), 5);
        for code in -2..10i64 {
            assert_eq!(gtr_fail_reconcile_gate(code), if !(0..=7).contains(&code) { -1 } else { i64::from(matches!(code, 0 | 1 | 7)) });
        }
        assert_eq!(gtr_fail_gate(true), 0);
        assert_eq!(gtr_fail_gate(false), 1);
        for from in -1..7i64 { for to in -1..7i64 {
            let exp = if !(0..=5).contains(&from) || !(0..=5).contains(&to) { -1 }
                else if from == to { 1 } else if from >= 3 { 0 } else { i64::from(to >= 3) };
            assert_eq!(gtr_snapshot_transition(from, to), exp);
        } }
        for prev in -2..4i64 { for idx in -1..5i64 { for len in -1..5i64 { for m in 0..4u32 {
            let (t, s) = (b(m, 0), b(m, 1));
            let exp = if len < 0 || prev < -1 || idx < 0 { -1 } else { i64::from(idx > prev && idx < len && t && s) };
            assert_eq!(gtr_terminal_segments_valid(prev, idx, len, t, s), exp);
        } } } }
    }
}

