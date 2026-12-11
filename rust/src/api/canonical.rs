//! Pure decisions of `lib/core/services/canonical_wire.dart`, flag/code/
//! index-only: no text, id, token or payload crosses. Key formatting,
//! receipt shaping, payload building and `_forget` equality stay Dart.
//!
//! Everything stateful stays Dart: revisions, prompts, retained mutations,
//! confirmation tokens, and the `_receipt` side effects (forget / settle /
//! retire superseded / store token). Dart keeps the originals as fallback
//! when the native library is unavailable, and the wire contract is
//! untouched: same keys, same shapes, same field order.

/// Dart `retryableFence` decision, flag-only: operation/data/revision/reason
/// equality stays Dart (guarded in Dart short-circuit order); only flags
/// cross. -1 decline (impossible guarded combination), 0 no, 1 retryable.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_retryable_fence_code(
    op_is_value_pick: bool,
    data_is_map: bool,
    revision_is_int: bool,
    reason_matches: bool,
) -> i32 {
    if (!op_is_value_pick && data_is_map)
        || (!data_is_map && revision_is_int)
        || (!revision_is_int && reason_matches)
    {
        return -1;
    }
    i32::from(op_is_value_pick && data_is_map && revision_is_int && reason_matches)
}

/// Dart `canonicalConfigAvailable` decision, flag-only: key/scope set
/// membership stays Dart (guarded); only flags cross. -1 decline, 0
/// unavailable, 1 available. Any scope value (even empty) counts as scoped.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_config_code(key_in_set: bool, has_scope: bool, key_scoped: bool) -> i32 {
    if (!has_scope && key_scoped) || (key_scoped && !key_in_set) {
        return -1;
    }
    i32::from(key_in_set && (!has_scope || key_scoped))
}

/// Dart `canonicalModelPick` decision, flag-only: trim/split/equality and
/// the model/provider text stay Dart; only counts/flags cross (guarded in
/// Dart short-circuit order). -1 decline, 0 null, 1 model only,
/// 2 model+provider. `--session` is stripped once by Dart before flag_count.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cn_model_pick_code(
    token_count: i64,
    first_empty: bool,
    first_starts_dash: bool,
    last_is_session: bool,
    flag_count: i64,
    flag0_is_provider: bool,
    provider_empty: bool,
    provider_starts_dash: bool,
) -> i32 {
    let expected_flags = token_count - 1 - i64::from(last_is_session);
    if token_count < 1
        || (first_empty && token_count > 1)
        || (first_empty && (first_starts_dash || last_is_session))
        || (last_is_session && token_count < 2)
        || flag_count != expected_flags
        || (flag_count != 2 && (flag0_is_provider || provider_empty || provider_starts_dash))
        || (!flag0_is_provider && (provider_empty || provider_starts_dash))
        || provider_empty
    {
        return -1;
    }
    if first_empty || first_starts_dash {
        return 0;
    }
    if flag_count == 0 {
        return 1;
    }
    if flag_count == 2 && flag0_is_provider && !provider_starts_dash {
        return 2;
    }
    0
}

/// Dart `CanonicalWire.promptRequestParams`: legacy-shaped server-request
/// params for a canonical approval/clarify prompt. Values pass through as
/// Dart `promptRequestParams` shape code, flag-only: kind equality and
/// every prompt value stay Dart (guarded); only flags cross. Bitmask:
/// bit0 clarify, bit1 answers, bit2 questions passthrough,
/// bit3 allow_permanent, bit4 edit. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cn_prompt_request_code(
    is_clarify: bool,
    choices_is_list: bool,
    choices_has_always: bool,
    answers_present: bool,
    questions_is_list: bool,
    multi_select_true: bool,
    edit_present: bool,
) -> i32 {
    if (!is_clarify && (answers_present || questions_is_list || multi_select_true))
        || (is_clarify && (choices_has_always || edit_present))
        || (choices_has_always && !choices_is_list)
        || (multi_select_true && questions_is_list)
    {
        return -1;
    }
    i32::from(is_clarify)
        | (i32::from(answers_present) << 1)
        | (i32::from(questions_is_list) << 2)
        | (i32::from(choices_has_always) << 3)
        | (i32::from(edit_present) << 4)
}

/// Dart `CanonicalWireRefusal.fromData` decision, flag-only: reason/kind
/// equality and method/subject text stay Dart. kind_index is guarded
/// (-1 sentinel when reason differs; -1 also means unknown kind).
/// -1 decline, 0 not a refusal, 1..=7 = kind_index+1.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_refusal_code(reason_matches: bool, kind_index: i32) -> i32 {
    if (!reason_matches && kind_index != -1) || !(-1..=6).contains(&kind_index) {
        return -1;
    }
    if reason_matches && kind_index >= 0 {
        kind_index + 1
    } else {
        0
    }
}

/// Dart `CanonicalWire._create` transform. Returns {"ok": params} or
/// Dart `_create` plan, flag/code/index-only: key names and every value
/// stay Dart. `key_codes` per input key (0 unknown, 1 reasoning_effort,
/// 2 fast, 3 room_plumbing, 4 service_tier, 5 cwd_explicit, 6 source,
/// 7 reasoning, 8 follow_profile_config, 9 other create key). Return
/// `[outcome, mask, unsupported_idx...]`; outcome 0 ok, 1 unsupported;
/// mask bit0 follow, bit1 reasoning, bit2 priority, bit3 normal,
/// bit4 source gui, bit5 drop cwd_explicit. Decline `[-1]`.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cn_create_plan(
    key_codes: Vec<i32>,
    room_plumbing_true: bool,
    effort_nonempty: bool,
    picked_tier_nonempty: bool,
    fast_code: i32,
    cwd_explicit_is_bool: bool,
    source_canonical: bool,
) -> Vec<i32> {
    let mut seen = [false; 10];
    for &code in &key_codes {
        if !(0..=9).contains(&code) || (code != 0 && code != 9 && seen[code as usize]) {
            return vec![-1];
        }
        seen[code as usize] = true;
    }
    if (room_plumbing_true && !seen[3])
        || (effort_nonempty && !seen[1])
        || (picked_tier_nonempty && !seen[4])
        || !(-1..=1).contains(&fast_code)
        || (fast_code != 0 && (picked_tier_nonempty || !seen[2]))
        || (cwd_explicit_is_bool && !seen[5])
        || (source_canonical && !seen[6])
    {
        return vec![-1];
    }
    let unsupported: Vec<i32> = key_codes
        .iter()
        .enumerate()
        .filter(|(_, &code)| code == 0)
        .map(|(i, _)| i as i32)
        .collect();
    let outcome = i32::from(!unsupported.is_empty());
    let mask = i32::from(room_plumbing_true)
        | (i32::from(effort_nonempty) << 1)
        | (i32::from(fast_code == 1) << 2)
        | (i32::from(fast_code == -1) << 3)
        | (i32::from(outcome == 0 && !source_canonical) << 4)
        | (i32::from(!cwd_explicit_is_bool) << 5);
    let mut out = vec![outcome, mask];
    out.extend(unsupported);
    out
}

/// Dart `_retireSuperseded` plan (CanonicalWireCore shadow slice): keys of
/// retained value-setting mutations of `owner` whose expected_revision is
/// Dart `_retireSuperseded` index plan, flag-only: owner/operation
/// equality and the mutation keys stay Dart (guarded); only flags and
/// revision counts cross. Decline `[-1]`; else strictly increasing
/// indices to remove. `expected == revision` is retained (strict `<`).
#[flutter_rust_bridge::frb(sync)]
pub fn cn_retire_superseded_plan(
    same_owner: Vec<bool>,
    value_op: Vec<bool>,
    expected_revisions: Vec<i64>,
    revision: i64,
) -> Vec<i32> {
    if same_owner.len() != value_op.len() || value_op.len() != expected_revisions.len() {
        return vec![-1];
    }
    let mut out = Vec::new();
    for i in 0..same_owner.len() {
        if (value_op[i] && !same_owner[i]) || (!value_op[i] && expected_revisions[i] != 0) {
            return vec![-1];
        }
        if value_op[i] && expected_revisions[i] < revision {
            out.push(i as i32);
        }
    }
    out
}

/// Dart `noteEvent` decision, flag-only: event/session/operation/status
/// equality and the confirmation token/payload stay Dart (guarded in Dart
/// short-circuit order); only flags and revision counts cross. Bitmask:
/// bit0 store revision, bit1 retire superseded, bit2 retain confirmation.
/// -1 decline (impossible guarded combination); valid codes {0,1,3,4,7}.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cn_note_event_code(
    has_session: bool,
    revision_is_int: bool,
    event_code: i32,
    same_session: bool,
    has_current: bool,
    current_revision: i64,
    revision: i64,
    confirm_op_model: bool,
    confirm_status: bool,
    confirm_is_string: bool,
    confirm_payload_is_map: bool,
) -> i32 {
    if !(0..=2).contains(&event_code)
        || (revision_is_int && !has_session)
        || (event_code != 0 && !(has_session && revision_is_int))
        || (same_session && event_code != 2)
        || (has_current && !(event_code == 2 && same_session))
        || (!has_current && current_revision != 0)
        || (!revision_is_int && revision != 0)
        || (confirm_op_model && event_code != 2)
        || (confirm_status && !confirm_op_model)
        || (confirm_is_string && !confirm_status)
        || (confirm_payload_is_map && !confirm_is_string)
    {
        return -1;
    }
    if event_code == 1 {
        return 1;
    }
    if event_code != 2 {
        return 0;
    }
    let current = if has_current { current_revision } else { -1 };
    let mut code = if same_session && revision > current { 3 } else { 0 };
    if confirm_payload_is_map {
        code |= 4;
    }
    code
}

/// Dart `_adoptSnapshotPrompts` validity plan: the prompts to record, as a
/// Dart `_adoptSnapshotPrompts` index plan, flag-only: kind/id equality,
/// the prompt payload and generations stay Dart (guarded chain); only
/// flags cross. Decline `[-1]`; else strictly increasing accepted
/// indices (`[]` valid, incl. no session / no prompts list).
#[flutter_rust_bridge::frb(sync)]
pub fn cn_snapshot_prompts_plan(
    has_session: bool,
    has_prompts: bool,
    is_map: Vec<bool>,
    kind_codes: Vec<i32>,
    id_is_string: Vec<bool>,
    generation_is_int: Vec<bool>,
) -> Vec<i32> {
    if (has_prompts && !has_session)
        || (!(has_session && has_prompts)
            && !(is_map.is_empty()
                && kind_codes.is_empty()
                && id_is_string.is_empty()
                && generation_is_int.is_empty()))
        || is_map.len() != kind_codes.len()
        || kind_codes.len() != id_is_string.len()
        || id_is_string.len() != generation_is_int.len()
    {
        return vec![-1];
    }
    let mut out = Vec::new();
    for i in 0..is_map.len() {
        if !(0..=2).contains(&kind_codes[i])
            || (kind_codes[i] != 0 && !is_map[i])
            || (id_is_string[i] && kind_codes[i] == 0)
            || (generation_is_int[i] && !id_is_string[i])
        {
            return vec![-1];
        }
        if generation_is_int[i] {
            out.push(i as i32);
        }
    }
    out
}

/// Dart `adoptPromptEvent` decision, flag-only: type equality and the
/// prompt id/generation/payload stay Dart (guarded). -1 decline,
/// 0 not a canonical prompt, 1 approval, 2 clarify.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_prompt_event_code(
    kind_code: i32,
    has_session: bool,
    id_is_string: bool,
    generation_is_int: bool,
) -> i32 {
    if !(0..=2).contains(&kind_code)
        || (kind_code == 0 && (has_session || id_is_string || generation_is_int))
        || (!has_session && (id_is_string || generation_is_int))
        || (!id_is_string && generation_is_int)
    {
        return -1;
    }
    if has_session && id_is_string && generation_is_int {
        kind_code
    } else {
        0
    }
}

/// Dart `_mutation` state plan (CanonicalWireCore slice): which retained
/// mutations to prune (another control of the same owner), and whether the
/// retained request answers, a fence is missing, or a new mutation is made.
/// Dart applies prune first, exactly like the original, then acts on action:
/// Dart `_mutation` plan, flag-only: key/owner equality and the retained
/// mutations stay Dart (guarded); only flags cross. Decline `[-1]`;
/// else `[action, prune_idx...]`, action 0 retained, 1 revision fence,
/// 2 generation fence, 3 create. Prune applies before every action.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_mutation_plan(
    is_key: Vec<bool>,
    same_owner: Vec<bool>,
    has_revision: bool,
    with_generation: bool,
    has_generation: bool,
) -> Vec<i32> {
    if is_key.len() != same_owner.len() || (has_generation && !with_generation) {
        return vec![-1];
    }
    let mut retained = false;
    let mut out = vec![0];
    for i in 0..is_key.len() {
        if same_owner[i] && is_key[i] {
            return vec![-1];
        }
        if is_key[i] {
            if retained {
                return vec![-1];
            }
            retained = true;
        }
        if same_owner[i] {
            out.push(i as i32);
        }
    }
    out[0] = if retained {
        0
    } else if !has_revision {
        1
    } else if with_generation && !has_generation {
        2
    } else {
        3
    };
    out
}

/// Dart `_promptResponse` selection plan: which held prompt answers, or a
/// stale refusal. prompts_json is a list of id/kind/session_id/generation;
/// generations_json maps session_id to its current generation or null.
/// Dart `_promptResponse` selection plan, flag-only: id/session/kind
/// equality and generations stay Dart (guarded); only flags cross.
/// Decline `[-1]`, `[0]` stale refusal, `[1, idx]` chosen. The shared
/// Dart tail still validates kind/requested/generation.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_prompt_response_plan(
    named_branch: bool,
    requested_is_string: bool,
    named_match: Vec<bool>,
    session_match: Vec<bool>,
    kind_match: Vec<bool>,
    requested_match: Vec<bool>,
) -> Vec<i32> {
    let n = named_match.len();
    if session_match.len() != n || kind_match.len() != n || requested_match.len() != n {
        return vec![-1];
    }
    let mut named_idx: Option<usize> = None;
    for i in 0..n {
        if (named_match[i] && !named_branch)
            || (session_match[i] && (named_branch || !requested_is_string))
            || (kind_match[i] && !(named_match[i] || session_match[i]))
            || (requested_match[i] && !(named_match[i] && requested_is_string))
        {
            return vec![-1];
        }
        if named_match[i] {
            if named_idx.is_some() {
                return vec![-1];
            }
            named_idx = Some(i);
        }
    }
    if named_branch {
        let Some(k) = named_idx else { return vec![0] };
        if !kind_match[k] || (requested_is_string && !requested_match[k]) {
            return vec![0];
        }
        return vec![1, k as i32];
    }
    if !requested_is_string {
        return vec![0];
    }
    let open: Vec<usize> = (0..n)
        .filter(|&i| session_match[i] && kind_match[i])
        .collect();
    if open.len() == 1 {
        vec![1, open[0] as i32]
    } else {
        vec![0]
    }
}

/// Dart `noteFailure` decision, flag-only: operation/reason text and the
/// error payload stay Dart (guarded); only flags and revision counts
/// cross. -1 decline, 0 noop, 1 apply, 2 apply + store revision.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_failure_code(
    has_operation: bool,
    reason_is_string: bool,
    revision_is_int: bool,
    has_current: bool,
    current_revision: i64,
    revision: i64,
) -> i32 {
    if (reason_is_string && !has_operation)
        || (revision_is_int && !reason_is_string)
        || (has_current && !revision_is_int)
        || (!has_current && current_revision != 0)
        || (!revision_is_int && revision != 0)
    {
        return -1;
    }
    if !reason_is_string {
        return 0;
    }
    let current = if has_current { current_revision } else { -1 };
    if revision_is_int && revision > current {
        2
    } else {
        1
    }
}

/// Dart `_botDelivery`: closed key set, author keyed by sender connection,
/// sender stamp qualified with that connection. ASCII-only sender fields;
/// Dart `_botDelivery` shape code, flag-only: sender text, trim, regex
/// and the stamp stay Dart (guarded). Bitmask bit0 strip sender keys,
/// bit1 author, bit2 stamp; valid {0,1,3,7}. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cn_bot_delivery_code(
    has_from_prefix: bool,
    profile_nonempty: bool,
    handle_relay_ok: bool,
    connection_relay_ok: bool,
    message_is_string: bool,
) -> i32 {
    if (profile_nonempty && !has_from_prefix)
        || ((handle_relay_ok || connection_relay_ok || message_is_string)
            && !profile_nonempty)
    {
        return -1;
    }
    i32::from(has_from_prefix)
        | (i32::from(profile_nonempty) << 1)
        | (i32::from(handle_relay_ok && connection_relay_ok && message_is_string) << 2)
}


/// Dart `prepare` dispatch plan (CanonicalWireCore slice): for the
/// mutation/activate/resume/generation/submission/refusal methods, the
/// action, operation, payload and session override. Config, create,
/// prompt-response, clarify-lock and bot methods keep their Dart paths
/// (their pure pieces already live here) and return action dart.
/// Dart `prepare` dispatch code, flag/code-only: method name, payload
/// and session stay Dart (guarded). method_code 0 default, 1 config.set,
/// 2 title, 3 archive, 4 compress, 5 branch trio, 6 cwd.set,
/// 7 workspace.move, 8 activate, 9 resume, 10 create, 11 interrupt trio,
/// 12 approval.respond, 13 clarify.respond, 14 clarify.lock,
/// 15 prompt.submit, 16 bot_relay.deliver. Action 0 same, 1 rename,
/// 2 archive, 3 compress, 4 branch, 5 workspace cwd, 6 workspace move,
/// 7 activate, 8 resume_strip, 9 generation, 10 submission_id,
/// 11 refusal not saved, 12 refusal method, 13 dart config, 14 dart
/// create, 15 dart prompt response, 16 dart clarify lock, 17 dart bot.
/// -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cn_prepare_code(
    method_code: i32,
    branch_through_nonnull: bool,
    branch_count_nonnull: bool,
    resume_has_lazy: bool,
    resume_has_inline: bool,
    generation_is_int: bool,
    submission_id_ok: bool,
    starts_connect: bool,
    is_owner_verb: bool,
    is_unserved: bool,
    owner_is_session: bool,
) -> i32 {
    if !(0..=16).contains(&method_code)
        || ((branch_through_nonnull || branch_count_nonnull) && method_code != 5)
        || ((resume_has_lazy || resume_has_inline) && method_code != 9)
        || (generation_is_int && method_code != 11)
        || (submission_id_ok && method_code != 15)
        || ((starts_connect || is_owner_verb || is_unserved || owner_is_session)
            && method_code != 0)
        || (starts_connect && is_unserved)
        || (is_owner_verb && !starts_connect)
        || (owner_is_session && !(starts_connect && !is_owner_verb))
    {
        return -1;
    }
    match method_code {
        1 => 13,
        2 => 1,
        3 => 2,
        4 => 3,
        5 => {
            if !branch_through_nonnull && branch_count_nonnull {
                11
            } else {
                4
            }
        }
        6 => 5,
        7 => 6,
        8 => 7,
        9 => {
            if resume_has_lazy || resume_has_inline {
                8
            } else {
                0
            }
        }
        10 => 14,
        11 => {
            if generation_is_int {
                0
            } else {
                9
            }
        }
        12 | 13 => 15,
        14 => 16,
        15 => {
            if submission_id_ok {
                0
            } else {
                10
            }
        }
        16 => 17,
        _ => {
            if is_unserved || (starts_connect && owner_is_session && !is_owner_verb) {
                12
            } else {
                0
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retryable_fence_matches_dart() {
        assert_eq!(cn_retryable_fence_code(true, true, true, true), 1);
        assert_eq!(cn_retryable_fence_code(false, false, false, false), 0);
        assert_eq!(cn_retryable_fence_code(true, true, false, false), 0);
        assert_eq!(cn_retryable_fence_code(true, false, false, false), 0);
        // Guarded flags true behind a failed guard decline.
        assert_eq!(cn_retryable_fence_code(false, true, false, false), -1);
        assert_eq!(cn_retryable_fence_code(true, false, true, false), -1);
        assert_eq!(cn_retryable_fence_code(true, true, false, true), -1);
    }

    #[test]
    fn config_available_matches_dart_sets() {
        assert_eq!(cn_config_code(true, false, false), 1);
        assert_eq!(cn_config_code(true, true, true), 1);
        assert_eq!(cn_config_code(true, true, false), 0);
        assert_eq!(cn_config_code(false, false, false), 0);
        assert_eq!(cn_config_code(true, false, true), -1);
        assert_eq!(cn_config_code(false, true, true), -1);
    }

    #[test]
    fn model_pick_matches_dart() {
        // model only; model+provider+session; model+session.
        assert_eq!(cn_model_pick_code(1, false, false, false, 0, false, false, false), 1);
        assert_eq!(cn_model_pick_code(4, false, false, true, 2, true, false, false), 2);
        assert_eq!(cn_model_pick_code(2, false, false, true, 0, false, false, false), 1);
        assert_eq!(cn_model_pick_code(1, false, true, false, 0, false, false, false), 0);
        assert_eq!(cn_model_pick_code(2, false, false, false, 1, false, false, false), 0);
        assert_eq!(cn_model_pick_code(3, false, false, false, 2, true, false, true), 0);
        assert_eq!(cn_model_pick_code(1, true, false, false, 0, false, false, false), 0);
        // Declines: impossible guarded combinations.
        assert_eq!(cn_model_pick_code(0, false, false, false, -1, false, false, false), -1);
        assert_eq!(cn_model_pick_code(2, true, false, false, 1, false, false, false), -1);
        assert_eq!(cn_model_pick_code(1, false, false, true, -1, false, false, false), -1);
        assert_eq!(cn_model_pick_code(3, false, false, false, 1, false, false, false), -1);
        assert_eq!(cn_model_pick_code(2, false, false, false, 1, true, false, false), -1);
        assert_eq!(cn_model_pick_code(3, false, false, false, 2, true, true, false), -1);
    }

    #[test]
    fn prompt_request_code_matches_dart() {
        assert_eq!(cn_prompt_request_code(false, true, true, false, false, false, true), 24);
        assert_eq!(cn_prompt_request_code(false, false, false, false, false, false, false), 0);
        assert_eq!(cn_prompt_request_code(true, true, false, false, false, true, false), 1);
        assert_eq!(cn_prompt_request_code(true, false, false, true, true, false, false), 7);
        assert_eq!(cn_prompt_request_code(false, true, false, true, false, false, false), -1);
        assert_eq!(cn_prompt_request_code(true, true, true, false, false, false, false), -1);
        assert_eq!(cn_prompt_request_code(false, false, true, false, false, false, false), -1);
        assert_eq!(cn_prompt_request_code(true, false, false, false, true, true, false), -1);
    }
    #[test]
    fn refusal_create_match_dart() {
        assert_eq!(cn_refusal_code(true, 0), 1);
        assert_eq!(cn_refusal_code(true, 6), 7);
        assert_eq!(cn_refusal_code(true, -1), 0);
        assert_eq!(cn_refusal_code(false, -1), 0);
        assert_eq!(cn_refusal_code(false, 0), -1);
        assert_eq!(cn_refusal_code(true, 7), -1);
        // source desktop, effort, fast true, cwd_explicit non-bool.
        assert_eq!(
            cn_create_plan(vec![6, 1, 2, 5], false, true, false, 1, false, false),
            vec![0, 0b110110]
        );
        assert_eq!(
            cn_create_plan(vec![0, 0], false, false, false, 0, false, false),
            vec![1, 0b100000, 0, 1]
        );
        assert_eq!(cn_create_plan(vec![6, 6], false, false, false, 0, false, true), vec![-1]);
        // Code 9 is a class of distinct create keys, duplicates legal.
        assert_eq!(
            cn_create_plan(vec![9, 9, 9, 6], false, false, false, 0, false, true),
            vec![0, 0b100000]
        );
        assert_eq!(cn_create_plan(vec![10], false, false, false, 0, false, false), vec![-1]);
        assert_eq!(cn_create_plan(vec![4], false, false, true, 1, false, false), vec![-1]);
        assert_eq!(cn_create_plan(vec![], true, false, false, 0, false, false), vec![-1]);
    }

    #[test]
    fn retire_superseded_matches_dart() {
        // model expected 2 < 3 retire; branch not value op; other owner;
        // archive expected 5 retained; expected == revision retained.
        assert_eq!(
            cn_retire_superseded_plan(
                vec![true, true, false, true, true],
                vec![true, false, false, true, true],
                vec![2, 0, 0, 5, 3],
                3
            ),
            vec![0]
        );
        assert_eq!(cn_retire_superseded_plan(vec![], vec![], vec![], 3), Vec::<i32>::new());
        assert_eq!(cn_retire_superseded_plan(vec![true], vec![], vec![], 3), vec![-1]);
        assert_eq!(
            cn_retire_superseded_plan(vec![false], vec![true], vec![1], 3),
            vec![-1]
        );
        assert_eq!(
            cn_retire_superseded_plan(vec![true], vec![false], vec![1], 3),
            vec![-1]
        );
    }

    #[test]
    fn group_c_index_plans_match_dart() {
        // mutation: prune same-owner others, retained beats fences.
        assert_eq!(
            cn_mutation_plan(vec![false, true, false], vec![true, false, false], false, true, false),
            vec![0, 0]
        );
        assert_eq!(cn_mutation_plan(vec![false], vec![true], false, false, false), vec![1, 0]);
        assert_eq!(cn_mutation_plan(vec![], vec![], true, true, false), vec![2]);
        assert_eq!(cn_mutation_plan(vec![], vec![], true, false, false), vec![3]);
        assert_eq!(cn_mutation_plan(vec![true, true], vec![false, false], true, false, false), vec![-1]);
        assert_eq!(cn_mutation_plan(vec![true], vec![true], true, false, false), vec![-1]);
        assert_eq!(cn_mutation_plan(vec![], vec![], true, false, true), vec![-1]);
        // snapshot: guarded chain, empty valid.
        assert_eq!(
            cn_snapshot_prompts_plan(true, true, vec![true, true, false], vec![1, 0, 0], vec![true, false, false], vec![true, false, false]),
            vec![0]
        );
        assert_eq!(cn_snapshot_prompts_plan(false, false, vec![], vec![], vec![], vec![]), Vec::<i32>::new());
        assert_eq!(cn_snapshot_prompts_plan(false, true, vec![], vec![], vec![], vec![]), vec![-1]);
        assert_eq!(
            cn_snapshot_prompts_plan(true, true, vec![true], vec![0], vec![true], vec![false]),
            vec![-1]
        );
        // prompt response: named hit/miss/kind, open 0/1/2.
        assert_eq!(
            cn_prompt_response_plan(true, true, vec![false, true], vec![false, false], vec![false, true], vec![false, true]),
            vec![1, 1]
        );
        assert_eq!(
            cn_prompt_response_plan(true, false, vec![false], vec![false], vec![false], vec![false]),
            vec![0]
        );
        assert_eq!(
            cn_prompt_response_plan(false, true, vec![false, false], vec![true, true], vec![true, false], vec![false, false]),
            vec![1, 0]
        );
        assert_eq!(
            cn_prompt_response_plan(false, true, vec![false, false], vec![true, true], vec![true, true], vec![false, false]),
            vec![0]
        );
        assert_eq!(
            cn_prompt_response_plan(false, false, vec![false], vec![true], vec![false], vec![false]),
            vec![-1]
        );
    }
    #[test]
    fn note_event_and_prompt_codes_match_dart() {
        assert_eq!(cn_note_event_code(true, true, 2, true, true, 3, 5, true, true, true, true), 7);
        assert_eq!(cn_note_event_code(true, true, 2, true, true, 3, 2, true, true, true, true), 4);
        assert_eq!(cn_note_event_code(true, true, 2, false, false, 0, 5, true, true, true, true), 4);
        assert_eq!(cn_note_event_code(true, true, 1, false, false, 0, 1, false, false, false, false), 1);
        assert_eq!(cn_note_event_code(false, false, 0, false, false, 0, 0, false, false, false, false), 0);
        assert_eq!(cn_note_event_code(true, false, 0, false, false, 0, 0, false, false, false, false), 0);
        assert_eq!(cn_note_event_code(true, true, 0, false, false, 0, 5, false, false, false, false), 0);
        assert_eq!(cn_note_event_code(true, true, 2, true, false, 0, 0, false, false, false, false), 3);
        assert_eq!(cn_note_event_code(true, true, 2, true, false, 0, -1, false, false, false, false), 0);
        assert_eq!(cn_note_event_code(true, true, 3, false, false, 0, 5, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(false, true, 0, false, false, 0, 5, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(true, false, 2, false, false, 0, 0, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(true, true, 1, true, false, 0, 5, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(true, true, 2, false, true, 3, 5, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(true, true, 2, true, false, 3, 5, false, false, false, false), -1);
        assert_eq!(cn_note_event_code(true, true, 2, true, true, 3, 5, false, true, false, false), -1);
        assert_eq!(cn_note_event_code(true, true, 2, true, true, 3, 5, true, true, false, true), -1);
        assert_eq!(cn_prompt_event_code(1, true, true, true), 1);
        assert_eq!(cn_prompt_event_code(2, true, true, true), 2);
        assert_eq!(cn_prompt_event_code(0, false, false, false), 0);
        assert_eq!(cn_prompt_event_code(1, false, false, false), 0);
        assert_eq!(cn_prompt_event_code(1, true, false, false), 0);
        assert_eq!(cn_prompt_event_code(1, true, true, false), 0);
        assert_eq!(cn_prompt_event_code(3, true, true, true), -1);
        assert_eq!(cn_prompt_event_code(0, true, false, false), -1);
        assert_eq!(cn_prompt_event_code(1, false, true, false), -1);
        assert_eq!(cn_prompt_event_code(1, true, false, true), -1);
    }

    #[test]
    fn failure_bot_plans_match_dart() {
        assert_eq!(cn_failure_code(true, true, true, true, 3, 9), 2);
        assert_eq!(cn_failure_code(true, true, false, false, 0, 0), 1);
        assert_eq!(cn_failure_code(false, false, false, false, 0, 0), 0);
        assert_eq!(cn_failure_code(true, true, true, true, 3, 3), 1);
        assert_eq!(cn_failure_code(true, true, true, false, 0, 0), 2);
        assert_eq!(cn_failure_code(true, true, true, false, 0, -1), 1);
        assert_eq!(cn_failure_code(false, true, false, false, 0, 0), -1);
        assert_eq!(cn_failure_code(true, false, true, false, 0, 9), -1);
        assert_eq!(cn_failure_code(true, true, false, true, 3, 0), -1);
        assert_eq!(cn_failure_code(true, true, true, false, 3, 9), -1);

        assert_eq!(cn_bot_delivery_code(true, true, true, true, true), 7);
        assert_eq!(cn_bot_delivery_code(true, true, false, true, true), 3);
        assert_eq!(cn_bot_delivery_code(false, false, false, false, false), 0);
        assert_eq!(cn_bot_delivery_code(true, false, false, false, false), 1);
        assert_eq!(cn_bot_delivery_code(false, true, false, false, false), -1);
        assert_eq!(cn_bot_delivery_code(true, false, true, false, false), -1);
    }

    #[test]
    fn prepare_code_matches_dart() {
        let f = false;
        assert_eq!(cn_prepare_code(2, f, f, f, f, f, f, f, f, f, f), 1);
        assert_eq!(cn_prepare_code(5, f, true, f, f, f, f, f, f, f, f), 11);
        assert_eq!(cn_prepare_code(5, true, true, f, f, f, f, f, f, f, f), 4);
        assert_eq!(cn_prepare_code(9, f, f, true, f, f, f, f, f, f, f), 8);
        assert_eq!(cn_prepare_code(9, f, f, f, f, f, f, f, f, f, f), 0);
        assert_eq!(cn_prepare_code(15, f, f, f, f, f, f, f, f, f, f), 10);
        assert_eq!(cn_prepare_code(15, f, f, f, f, f, true, f, f, f, f), 0);
        assert_eq!(cn_prepare_code(0, f, f, f, f, f, f, f, f, true, f), 12);
        assert_eq!(cn_prepare_code(0, f, f, f, f, f, f, true, true, f, f), 0);
        assert_eq!(cn_prepare_code(0, f, f, f, f, f, f, true, f, f, true), 12);
        assert_eq!(cn_prepare_code(1, f, f, f, f, f, f, f, f, f, f), 13);
        assert_eq!(cn_prepare_code(11, f, f, f, f, true, f, f, f, f, f), 0);
        assert_eq!(cn_prepare_code(11, f, f, f, f, f, f, f, f, f, f), 9);
        assert_eq!(cn_prepare_code(17, f, f, f, f, f, f, f, f, f, f), -1);
        assert_eq!(cn_prepare_code(2, true, f, f, f, f, f, f, f, f, f), -1);
        assert_eq!(cn_prepare_code(0, f, f, f, f, f, f, true, f, true, f), -1);
    }
}
