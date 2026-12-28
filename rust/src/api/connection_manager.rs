//! Connection manager decisions. Dart keeps secure storage, sockets, HTTP,
//! maps and objects and executes every side effect; the Dart originals are
//! not a fallback for a declined plan. Secrets (api key, token,
//! password, cookie, ticket, header values, message content), ids, route,
//! method, role and error-code text never cross: only presence, type and
//! equality flags, status codes, counts and lengths do. Impossible flag
//! combinations return -1, which Dart treats as a fail-loud plan error
//! (throws), never a Dart-original decision.

fn b(v: bool) -> i32 {
    i32::from(v)
}

/// Credential bundle empty: 1 nothing to store. Presence flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_credentials_empty_code(
    api_key_empty: bool,
    has_dashboard_password: bool,
    has_client_key_password: bool,
    has_deployment_token: bool,
    headers_empty: bool,
) -> i32 {
    b(api_key_empty
        && !has_dashboard_password
        && !has_client_key_password
        && !has_deployment_token
        && headers_empty)
}

/// Stored credential field types invalid: 1 reject the bundle.
/// Each pair is (present, is string); values never cross.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn cm_decode_type_invalid_code(
    api_key_present: bool,
    api_key_is_string: bool,
    dashboard_password_present: bool,
    dashboard_password_is_string: bool,
    client_key_password_present: bool,
    client_key_password_is_string: bool,
    deployment_token_present: bool,
    deployment_token_is_string: bool,
) -> i32 {
    b((api_key_present && !api_key_is_string)
        || (dashboard_password_present && !dashboard_password_is_string)
        || (client_key_password_present && !client_key_password_is_string)
        || (deployment_token_present && !deployment_token_is_string))
}

/// Stored custom headers type invalid: 1 reject the bundle.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_headers_type_invalid_code(has_headers: bool, is_map: bool) -> i32 {
    b(has_headers && !is_map)
}

/// Trimmed secret present: 1 keep it, 0 store null. Presence flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_trimmed_secret_present_code(has_value: bool, trimmed_empty: bool) -> i32 {
    b(has_value && !trimmed_empty)
}

/// Optional non-secret trimmed value: 1 present, 0 null/blank.
/// Dart computes trim (Unicode whitespace) and sends flags only;
/// the value itself never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_optional_trimmed_code(has_value: bool, trimmed_empty: bool) -> i32 {
    if !has_value && !trimmed_empty {
        -1
    } else {
        b(has_value && !trimmed_empty)
    }
}

/// Legacy plaintext credential fields present: 1 migrate under mutation.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_legacy_fields_code(
    has_api_key: bool,
    has_dashboard_password: bool,
    has_legacy_cert_password: bool,
) -> i32 {
    b(has_api_key || has_dashboard_password || has_legacy_cert_password)
}

/// Migration pick: 1 secure-store value wins, 0 legacy value.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_migration_pick_code(existing_present: bool) -> i32 {
    b(existing_present)
}

/// Push binding refresh route: 1 refresh directly (list tail held),
/// 0 run inside a saved-list transaction.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_refresh_push_route_code(has_saved_list_tail: bool) -> i32 {
    b(has_saved_list_tail)
}

/// Push consent metadata: 1 exactly one saved row.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_push_metadata_code(row_count: i32) -> i32 {
    b(row_count == 1)
}

/// Tailnet enable gate: 0 ok, 1 unsupported reason, 2 no native support.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_tailnet_enable_code(
    enabled: bool,
    has_unsupported_reason: bool,
    native_present: bool,
) -> i32 {
    if !enabled {
        0
    } else if has_unsupported_reason {
        1
    } else if !native_present {
        2
    } else {
        0
    }
}

/// Rollback message variant: 1 restored wording, 0 incomplete wording.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_restored_message_code(restored: bool) -> i32 {
    b(restored)
}

/// Import keep: 1 incoming row may be kept (never the local device).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_import_keep_code(is_local_device: bool, id_is_local_device: bool) -> i32 {
    b(!is_local_device && !id_is_local_device)
}

/// Import removal on replace: 1 current row is removed.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_import_removed_code(is_local_device: bool, in_keep_set: bool) -> i32 {
    b(!is_local_device && !in_keep_set)
}

/// Single-login reject: 1 local-device method must use its own save path.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_single_login_reject_code(is_local_device: bool) -> i32 {
    b(is_local_device)
}

/// Index found: 1 index is valid.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_found_code(index: i32) -> i32 {
    b(index >= 0)
}

/// Resolved custom headers route: 0 cleared empty, 1 new headers,
/// 2 existing headers, 3 empty. Header values never cross.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_resolved_headers_route_code(
    clear_headers: bool,
    has_new_headers: bool,
    has_existing: bool,
) -> i32 {
    if clear_headers {
        0
    } else if has_new_headers {
        1
    } else if has_existing {
        2
    } else {
        3
    }
}

/// Resolved deployment token route: 0 new token, 1 null, 2 existing token.
/// Only presence flags cross, never the token.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_resolved_token_route_code(
    is_token_method: bool,
    has_clean_token: bool,
    clear_token: bool,
    has_existing: bool,
) -> i32 {
    if is_token_method && has_clean_token {
        0
    } else if clear_token || !is_token_method {
        1
    } else if has_existing {
        2
    } else {
        1
    }
}

/// Single-login label route: 0 supplied label, 1 existing label, 2 host.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_label_route_code(has_label: bool, has_existing: bool) -> i32 {
    if has_label {
        0
    } else if has_existing {
        1
    } else {
        2
    }
}

/// Password sign-in field keep: 1 keep the field. Field presence only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_signin_field_code(is_password_method: bool, field_present: bool) -> i32 {
    b(is_password_method && field_present)
}

/// Fleet kind route: 0 keep cloud, 1 supplied kind, 2 existing kind, 3 null.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_fleet_kind_route_code(
    has_existing: bool,
    existing_is_cloud: bool,
    has_fleet_kind: bool,
) -> i32 {
    if has_existing && existing_is_cloud {
        0
    } else if has_fleet_kind {
        1
    } else if has_existing {
        2
    } else {
        3
    }
}

/// Local device port invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_local_port_invalid_code(port: i32) -> i32 {
    b(port <= 0 || port > 65535)
}

/// Local device label route: 0 supplied label, 1 existing label,
/// 2 default label. Dart computes trim and sends flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_local_label_code(
    label_is_empty: bool,
    label_trimmed_empty: bool,
    has_existing: bool,
) -> i32 {
    if label_is_empty && !label_trimmed_empty {
        -1
    } else if !label_trimmed_empty {
        0
    } else if has_existing {
        1
    } else {
        2
    }
}

/// Tailnet origin change: 1 throw (disable tailnet first).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_tailnet_origin_change_code(
    tailnet_enabled: bool,
    host_same: bool,
    port_same: bool,
    https_same: bool,
) -> i32 {
    b(tailnet_enabled && (!host_same || !port_same || !https_same))
}

/// Clear-field flag: 1 an explicitly blank value clears the field.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_clear_field_code(has_value: bool, trimmed_empty: bool) -> i32 {
    b(has_value && trimmed_empty)
}

/// Gateway profile invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_profile_invalid_code(has_normalized: bool, is_valid: bool) -> i32 {
    b(has_normalized && !is_valid)
}

/// Gateway profile result route: 1 reuse current connection,
/// 0 read credentials back.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_gateway_profile_route_code(has_current: bool, current_id_matches: bool) -> i32 {
    b(has_current && current_id_matches)
}

/// Forget browser sign-in: 1 no remaining connection uses the url.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_forget_signin_code(has_url: bool, still_used: bool) -> i32 {
    b(has_url && !still_used)
}

/// Reset row scan bitmask: bit0 certificate seen, bit1 collect the id.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_reset_row_code(
    is_map: bool,
    has_certificate_map: bool,
    id_is_string: bool,
    id_non_empty: bool,
) -> i32 {
    let mut code = 0;
    if is_map && has_certificate_map {
        code |= 1;
    }
    if is_map && id_is_string && id_non_empty {
        code |= 2;
    }
    code
}

/// Native bound connection collect: 1 collect the id.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_bound_push_code(bound_is_string: bool, bound_non_empty: bool) -> i32 {
    b(bound_is_string && bound_non_empty)
}

/// Certificate directories changed: 1 collect unreferenced files.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_cert_dirs_changed_code(same_length: bool, contains_all: bool) -> i32 {
    b(!(same_length && contains_all))
}

/// Legacy certificate password present: 1 legacy field.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_legacy_cert_password_code(certificate_is_map: bool, has_key: bool) -> i32 {
    b(certificate_is_map && has_key)
}

/// Write credentials route: 1 delete the bundle, 0 write it.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_write_credentials_route_code(is_empty: bool) -> i32 {
    b(is_empty)
}

/// Verify cleared bundle: 1 throw (read-back still present).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_verify_clear_code(has_read_back: bool) -> i32 {
    b(has_read_back)
}

/// Verify written bundle: 1 throw (read-back differs).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_verify_write_code(read_back_matches: bool) -> i32 {
    b(!read_back_matches)
}

/// Health message route: 0 empty, 1 key rejected, 2 key required,
/// 3 not found, 4 http status, 5 unreachable. Key presence only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_health_message_code(
    is_healthy: bool,
    status_code: Option<i32>,
    api_key_provided: bool,
) -> i32 {
    if is_healthy {
        0
    } else if matches!(status_code, Some(401) | Some(403)) {
        if api_key_provided {
            1
        } else {
            2
        }
    } else if status_code == Some(404) {
        3
    } else if status_code.is_some() {
        4
    } else {
        5
    }
}

/// HTTP 200 gate: 1 ok.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_http_ok_code(status_code: i32) -> i32 {
    b(status_code == 200)
}

/// HTTP 2xx gate: 1 success.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_http_success_code(status_code: i32) -> i32 {
    b((200..300).contains(&status_code))
}

/// Continuation rows present: 1 return the newest continuation.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_continuation_code(count: i32) -> i32 {
    b(count > 0)
}

/// Exact session return: 1 the exact row is a continuation tip.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_exact_return_code(
    id_matches: bool,
    has_lineage_root: bool,
    lineage_matches: bool,
) -> i32 {
    b(id_matches && has_lineage_root && !lineage_matches)
}

/// Pin bound update: the larger of pins and the previous bound.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_pin_bound(pins: i32, pin_bound: i32) -> i32 {
    pins.max(pin_bound)
}

/// Zero-new page counter update.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_zero_new_pages(new_rows: i32, zero_new_pages: i32) -> i32 {
    if new_rows == 0 {
        zero_new_pages + 1
    } else {
        0
    }
}

/// Session lookup done: 1 zero-new pages passed the pin bound.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_lookup_done_code(zero_new_pages: i32, pin_bound: i32, page_size: i32) -> i32 {
    let threshold = if pin_bound == 0 {
        1
    } else {
        pin_bound / page_size + 1
    };
    b(zero_new_pages >= threshold)
}

/// Session not found: 1 authoritative session_not_found error.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_session_not_found_code(status_code: i32, error_is_session_not_found: bool) -> i32 {
    // Dart guards the flag behind the 404 check.
    if error_is_session_not_found && status_code != 404 {
        -1
    } else {
        b(status_code == 404 && error_is_session_not_found)
    }
}

/// Rename saved-title invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_rename_saved_invalid_code(
    saved_is_map: bool,
    id_matches: bool,
    title_is_string: bool,
    title_trimmed_empty: bool,
) -> i32 {
    b(!saved_is_map || !id_matches || !title_is_string || title_trimmed_empty)
}

/// Blank non-secret value: 1 blank after trim. Dart computes trim
/// and sends the flag only; the value itself never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_blank_code(is_empty: bool, trimmed_empty: bool) -> i32 {
    if is_empty && !trimmed_empty {
        -1
    } else {
        b(trimmed_empty)
    }
}

/// Archive unpin in same request: 1 include pinned false.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_archive_unpin_code(archived: bool, clear_pin: bool) -> i32 {
    b(archived && clear_pin)
}

/// Archive saved-state invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_archive_saved_invalid_code(
    saved_is_map: bool,
    id_matches: bool,
    archived_matches: bool,
    unpin: bool,
    pinned_is_false: bool,
) -> i32 {
    b(!saved_is_map || !id_matches || !archived_matches || (unpin && !pinned_is_false))
}

/// Archive follow-up unpin: 1 clear a still-pinned archived chat.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_archive_followup_unpin_code(archived: bool, unpin: bool, pinned_is_true: bool) -> i32 {
    b(archived && !unpin && pinned_is_true)
}

/// Pin error route: 0 none, 1 session not found, 2 unsupported field.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_pin_error_code(
    status_code: i32,
    error_is_session_not_found: bool,
    error_is_unsupported_field: bool,
) -> i32 {
    // Dart guards each flag behind its status check.
    if (error_is_session_not_found && error_is_unsupported_field)
        || (error_is_session_not_found && status_code != 404)
        || (error_is_unsupported_field && status_code != 400)
    {
        -1
    } else if status_code == 404 && error_is_session_not_found {
        1
    } else if status_code == 400 && error_is_unsupported_field {
        2
    } else {
        0
    }
}

/// Pin saved-state invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_pin_saved_invalid_code(
    saved_is_map: bool,
    id_matches: bool,
    pinned_matches: bool,
) -> i32 {
    b(!saved_is_map || !id_matches || !pinned_matches)
}

/// Messages arguments invalid: 0 ok, 1 negative limit, 2 negative offset.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_messages_args_invalid_code(has_limit: bool, limit: i32, offset: i32) -> i32 {
    if has_limit && limit < 0 {
        1
    } else if offset < 0 {
        2
    } else {
        0
    }
}

/// Messages query bitmask: bit0 limit, bit1 offset, bit2 latest order.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_messages_query_code(has_limit: bool, offset: i32, latest: bool) -> i32 {
    let mut code = 0;
    if has_limit {
        code |= 1;
    }
    if offset != 0 {
        code |= 2;
    }
    if latest {
        code |= 4;
    }
    code
}

/// Delete session route: 0 already gone, 1 throw, 2 deleted.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_delete_session_code(status_code: i32) -> i32 {
    if status_code == 404 {
        0
    } else if (200..300).contains(&status_code) {
        2
    } else {
        1
    }
}

/// Models fallback: 1 use the default model list.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_models_fallback_code(status_code: i32) -> i32 {
    b(status_code != 200)
}

/// Approval canonical control: 1 canonical.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_canonical_code(canonical_control: bool, has_generation: bool) -> i32 {
    b(canonical_control || has_generation)
}

/// Approval generation invalid: 1 present but not an int.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_generation_invalid_code(has_generation: bool, is_int: bool) -> i32 {
    b(has_generation && !is_int)
}

/// Approval canonical detection from a run row: 1 canonical.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_detect_code(
    canonical: bool,
    has_pending_controls: bool,
    has_execution_generation: bool,
) -> i32 {
    b(canonical || has_pending_controls || has_execution_generation)
}

/// Approval prompt match: 1 exactly one pending prompt.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_match_code(match_count: i32) -> i32 {
    b(match_count == 1)
}

/// Approval generation mismatch: 1 invalid generation.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_generation_mismatch_code(is_int: bool, matches_run: bool) -> i32 {
    b(!is_int || !matches_run)
}

/// Approval identity missing: 1 canonical without a prompt id.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_identity_code(
    canonical: bool,
    has_request_id: bool,
    request_id_empty: bool,
) -> i32 {
    b(canonical && (!has_request_id || request_id_empty))
}

/// Approval conflict: 1 stale or no longer pending.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_approval_conflict_code(
    status_code: i32,
    error_is_stale_generation: bool,
    error_is_approval_not_pending: bool,
) -> i32 {
    if (error_is_stale_generation && error_is_approval_not_pending)
        || ((error_is_stale_generation || error_is_approval_not_pending) && status_code != 409)
    {
        -1
    } else {
        b(status_code == 409 && (error_is_stale_generation || error_is_approval_not_pending))
    }
}

/// Approval confirmed: 1 the response confirms the answer.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cm_approval_confirmed_code(
    is_map: bool,
    canonical: bool,
    run_matches: bool,
    prompt_matches: bool,
    status_is_resolved: bool,
    status_is_already_resolved: bool,
    object_matches: bool,
) -> i32 {
    // Dart guards run/prompt/status behind map+canonical and object
    // behind map+non-canonical; one status cannot equal both spellings.
    if status_is_resolved && status_is_already_resolved {
        -1
    } else if !is_map
        && (run_matches
            || prompt_matches
            || status_is_resolved
            || status_is_already_resolved
            || object_matches)
    {
        -1
    } else if canonical && object_matches {
        -1
    } else if !canonical
        && (run_matches || prompt_matches || status_is_resolved || status_is_already_resolved)
    {
        -1
    } else if !is_map {
        0
    } else if canonical {
        b(run_matches && prompt_matches && (status_is_resolved || status_is_already_resolved))
    } else {
        b(object_matches)
    }
}

/// Set session model create route: 0 created, 1 throw, 2 already exists.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_set_session_model_code(status_code: i32) -> i32 {
    if status_code == 409 {
        2
    } else if (200..300).contains(&status_code) {
        0
    } else {
        1
    }
}

/// Chat history role: 1 assistant, 0 user. Equality flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_chat_role_code(role_is_agent: bool, role_is_assistant: bool) -> i32 {
    if role_is_agent && role_is_assistant {
        -1
    } else {
        b(role_is_agent || role_is_assistant)
    }
}

/// Chat history content skip: 1 skip the row. Content never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_chat_content_skip_code(content_is_null: bool, content_is_empty_string: bool) -> i32 {
    b(content_is_null || content_is_empty_string)
}

/// Latest message already last: 1 replace instead of append.
/// Content equality flags only; content never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_chat_already_last_code(
    has_image: bool,
    messages_empty: bool,
    last_role_is_user: bool,
    content_matches_latest: bool,
    content_matches_content: bool,
) -> i32 {
    b(!has_image
        && !messages_empty
        && last_role_is_user
        && (content_matches_latest || content_matches_content))
}

/// Chat append route: 0 replace last, 1 append, 2 add nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_chat_append_code(already_last: bool, latest_non_empty: bool, has_image: bool) -> i32 {
    if already_last {
        0
    } else if latest_non_empty || has_image {
        1
    } else {
        2
    }
}

/// SSE batch route: 1 decode the batch in Rust, 0 stay in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_sse_batch_code(frame_count: i32, total_chars: i32) -> i32 {
    b(frame_count >= 2 || total_chars >= 1024)
}

/// Stream provider include: 1 include the trimmed provider.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_provider_code(has_provider: bool, provider_trimmed_non_empty: bool) -> i32 {
    b(has_provider && provider_trimmed_non_empty)
}

/// Stream done error: 1 ended without a completed reply.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_done_code(
    assistant_text_seen: bool,
    tool_calls_seen: bool,
    successful_finish_seen: bool,
) -> i32 {
    b(!assistant_text_seen || (tool_calls_seen && !successful_finish_seen))
}

/// Stream EOF error: 1 ended before completion.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_eof_code(
    buffer_trimmed_non_empty: bool,
    assistant_text_seen: bool,
    successful_finish_seen: bool,
) -> i32 {
    b(buffer_trimmed_non_empty || !assistant_text_seen || !successful_finish_seen)
}

/// Owns stream: 1 this send still owns the live stream.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_owns_stream_code(cancelled: bool, identical: bool) -> i32 {
    b(!cancelled && identical)
}

/// Password auth in use: 1 username and password present.
/// Presence flags only; neither value crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_uses_password_auth_code(
    has_username: bool,
    username_non_empty: bool,
    has_password: bool,
    password_non_empty: bool,
) -> i32 {
    b(has_username && username_non_empty && has_password && password_non_empty)
}

/// Reset auth gate: 1 proceed with the reset.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_reset_auth_code(has_generation: bool, generation_matches: bool) -> i32 {
    b(!has_generation || generation_matches)
}

/// Cache fetched credential: 1 still the active generation.
/// Cookie/token values never cross.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_credential_cache_code(generation_matches: bool, identical_in_flight: bool) -> i32 {
    b(generation_matches && identical_in_flight)
}

/// Dashboard login status route: 0 ok, 1 invalid credentials, 2 failure.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_login_status_code(status_code: i32) -> i32 {
    if status_code == 200 {
        0
    } else if status_code == 401 {
        1
    } else {
        2
    }
}

/// Login cookie route: 0 no access cookie, 1 access only,
/// 2 access plus sign-in binding. Cookie values never cross.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_cookie_route_code(has_access: bool, has_sign_in: bool) -> i32 {
    if !has_access {
        0
    } else if has_sign_in {
        2
    } else {
        1
    }
}

/// SPA token fetch route: 0 ok, 1 not reachable, 2 token not found.
/// The token never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_token_fetch_code(status_code: i32, has_match: bool) -> i32 {
    if status_code != 200 {
        1
    } else if !has_match {
        2
    } else {
        0
    }
}

/// Bearer header route: 0 no session, 1 use session, 2 refresh first.
/// Token equality flag only; the token never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_bearer_refresh_code(has_session: bool, has_stale: bool, stale_matches: bool) -> i32 {
    if !has_session {
        0
    } else if has_stale && stale_matches {
        2
    } else {
        1
    }
}

/// Dashboard auth route: 0 deployment token, 1 bearer, 2 proxied,
/// 3 password cookie, 4 SPA token. Presence flags only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_auth_route_code(
    has_deployment_token: bool,
    has_bearer: bool,
    proxied: bool,
    uses_password_auth: bool,
) -> i32 {
    if has_deployment_token {
        0
    } else if has_bearer {
        1
    } else if proxied {
        2
    } else if uses_password_auth {
        3
    } else {
        4
    }
}

/// Retry once after 401: 1 reset auth and retry.
/// Deployment token presence only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_retry_401_code(status_code: i32, retried: bool, has_deployment_token: bool) -> i32 {
    b(status_code == 401 && !retried && !has_deployment_token)
}

/// Managed SSH operation invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_managed_ssh_invalid_code(method_code: i32, has_connection_id: bool) -> i32 {
    // Dart switch: GET 0, POST 1, DELETE 2, anything else 3.
    if !(0..=3).contains(&method_code) {
        -1
    } else {
        b(method_code == 3 || (!has_connection_id && method_code != 0))
    }
}

/// Workspace route invalid: 1 empty route or a bad segment. Dart checks
/// each segment (empty, dot segments, separator/control characters) and
/// sends only the count and the any-invalid flag; segment text, which can
/// carry connection ids, never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_workspace_route_invalid_code(segment_count: i32, any_segment_invalid: bool) -> i32 {
    if segment_count < 0 || (segment_count == 0 && any_segment_invalid) {
        -1
    } else {
        b(segment_count == 0 || any_segment_invalid)
    }
}

/// Git operation invalid: 1 unsupported operation or body shape.
/// Body values never cross; only shape flags do.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_git_operation_invalid_code(
    fields_present: bool,
    segment_count: i32,
    any_segment_invalid: bool,
    path_is_string: bool,
    path_empty: bool,
    has_unknown_key: bool,
) -> i32 {
    // Dart split always yields at least one segment; path_empty and
    // has_unknown_key are guarded behind their presence checks.
    if segment_count < 1
        || (!path_is_string && path_empty)
        || (!fields_present && has_unknown_key)
    {
        -1
    } else {
        b(!fields_present
            || segment_count < 2
            || !path_is_string
            || path_empty
            || has_unknown_key
            || any_segment_invalid)
    }
}

/// Workspace exclusive modes invalid: 1 more than one special mode.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_workspace_exclusive_code(
    mint_ticket: bool,
    has_file_replacement: bool,
    has_git_post: bool,
) -> i32 {
    let count = i32::from(mint_ticket) + i32::from(has_file_replacement) + i32::from(has_git_post);
    b(count > 1)
}

/// Fleet update route invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_fleet_update_invalid_code(
    start_fleet_update: bool,
    route_is_hermes_update: bool,
    query_empty: bool,
    patch_direction: bool,
    make_webapp_primary: bool,
    mint_ticket: bool,
) -> i32 {
    // Dart guards the route flag behind start_fleet_update.
    if route_is_hermes_update && !start_fleet_update {
        -1
    } else {
        b(start_fleet_update
            && (!route_is_hermes_update
            || !query_empty
            || patch_direction
            || make_webapp_primary
            || mint_ticket))
    }
}

/// Webapp operation invalid: 1 throw.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn cm_webapp_invalid_code(
    patch_direction: bool,
    route_is_ui_preferences: bool,
    direction_code: i32,
    make_webapp_primary: bool,
    segment_count: i32,
    first_is_gateway_connections: bool,
    last_is_primary: bool,
    query_empty: bool,
    mint_ticket: bool,
) -> i32 {
    // Dart direction switch: auto 0, ltr 1, rtl 2, other/null 3. The route
    // flag is guarded behind patching, first/last flags behind a primary
    // request with exactly three segments.
    if !(0..=3).contains(&direction_code)
        || (!patch_direction && (route_is_ui_preferences || direction_code != 3))
        || ((first_is_gateway_connections || last_is_primary)
            && !(make_webapp_primary && segment_count == 3))
        || segment_count < 0
    {
        -1
    } else {
        b((patch_direction && (!route_is_ui_preferences || direction_code == 3))
            || (make_webapp_primary
                && (segment_count != 3 || !first_is_gateway_connections || !last_is_primary))
            || ((patch_direction || make_webapp_primary) && (!query_empty || mint_ticket)))
    }
}

/// File replacement route invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_file_write_invalid_code(
    file_write: bool,
    route_is_fs_replace_text: bool,
    patch_direction: bool,
    make_webapp_primary: bool,
    start_fleet_update: bool,
    mint_ticket: bool,
) -> i32 {
    // Dart guards the route flag behind file_write.
    if route_is_fs_replace_text && !file_write {
        -1
    } else {
        b(file_write
            && (!route_is_fs_replace_text
                || patch_direction
                || make_webapp_primary
                || start_fleet_update
                || mint_ticket))
    }
}

/// Profile method invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_profile_method_invalid_code(
    has_profile_method: bool,
    method_code: i32,
    file_write: bool,
    patch_direction: bool,
    make_webapp_primary: bool,
    start_fleet_update: bool,
    mint_ticket: bool,
) -> i32 {
    // Dart switch: GET 0, POST 1, PUT 2, PATCH 3, DELETE 4, other/null 5.
    if !(0..=5).contains(&method_code) || (!has_profile_method && method_code != 5) {
        -1
    } else {
        b(has_profile_method
            && (method_code == 5
                || file_write
                || patch_direction
                || make_webapp_primary
                || start_fleet_update
                || mint_ticket))
    }
}

/// Workspace request method route: 0 profile method, 1 PATCH,
/// 2 POST, 3 GET.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_workspace_method_code(
    has_profile_method: bool,
    patch_direction: bool,
    mint_ticket: bool,
    make_webapp_primary: bool,
    start_fleet_update: bool,
    file_write: bool,
    has_git_post: bool,
) -> i32 {
    if has_profile_method {
        0
    } else if patch_direction {
        1
    } else if mint_ticket || make_webapp_primary || start_fleet_update || file_write || has_git_post
    {
        2
    } else {
        3
    }
}

/// Workspace timeout seconds: managed SSH waits longer.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_workspace_timeout_seconds(managed_ssh: bool) -> i32 {
    if managed_ssh {
        300
    } else {
        20
    }
}

/// Workspace response too large: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_workspace_too_large_code(current_len: i64, chunk_len: i64, limit: i64) -> i32 {
    b(current_len + chunk_len > limit)
}

/// Terminal ticket payload invalid: 1 throw. Ticket presence only.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_ticket_invalid_code(
    is_map: bool,
    ticket_is_string: bool,
    ticket_empty: bool,
    ttl_is_int: bool,
    ttl_seconds: i64,
) -> i32 {
    b(!is_map || !ticket_is_string || ticket_empty || !ttl_is_int || ttl_seconds <= 0)
}

/// Decode map response route: 0 empty body, 1 map, 2 wrap as data.
/// Body content never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_decode_map_route_code(trimmed_empty: bool, is_map: bool) -> i32 {
    if trimmed_empty {
        0
    } else if is_map {
        1
    } else {
        2
    }
}

/// Byte budget invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_max_bytes_invalid_code(has_max_bytes: bool, max_bytes: i64) -> i32 {
    b(has_max_bytes && max_bytes <= 0)
}

/// Byte budget exceeded: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_download_too_large_code(size: i64, max_bytes: i64) -> i32 {
    b(size > max_bytes)
}

/// List response route: 0 list, 1 data list, 2 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_list_response_route_code(is_list: bool, is_map: bool, data_is_list: bool) -> i32 {
    if is_list {
        0
    } else if is_map && data_is_list {
        1
    } else {
        2
    }
}

/// Archived paging limits invalid: 1 throw.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_archived_paging_invalid_code(
    page_size: i32,
    has_max_pages: bool,
    max_pages: i32,
    has_first_page_size: bool,
    first_page_size: i32,
) -> i32 {
    b(!(1..=100).contains(&page_size)
        || (has_max_pages && max_pages < 1)
        || (has_first_page_size && !(1..=100).contains(&first_page_size)))
}

/// Archived window update: new zero-new row count and exhausted flag.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_archived_window_plan(
    rows_empty: bool,
    new_rows: i32,
    zero_new_window_rows: i32,
    limit: i32,
    pin_bound: i32,
) -> Vec<i32> {
    if rows_empty || new_rows == 0 {
        let zero = zero_new_window_rows + limit;
        vec![zero, b(zero > pin_bound)]
    } else {
        vec![0, 0]
    }
}

/// Provider OAuth unavailable route: 0 available, 1 https required,
/// 2 authentication required. Scheme/host equality and credential
/// presence flags only; scheme and host text stay in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_oauth_unavailable_code(
    scheme_is_https: bool,
    loopback: bool,
    proxied: bool,
    uses_password_auth: bool,
    uses_browser_sign_in: bool,
    has_deployment_token: bool,
) -> i32 {
    if !scheme_is_https && !loopback {
        1
    } else if !proxied
        && !uses_password_auth
        && !uses_browser_sign_in
        && !has_deployment_token
        && !loopback
    {
        2
    } else {
        0
    }
}

/// OAuth identifier valid: 1 valid, 0 not, -1 decline impossible
/// flags. Dart guards the character-class check behind the length
/// bound; the identifier itself never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_oauth_id_valid_code(length: i32, all_token_chars: bool) -> i32 {
    if length < 0 || (length > 256 && all_token_chars) {
        return -1;
    }
    b((1..=256).contains(&length) && all_token_chars)
}

/// OAuth callback invalid: 1 throw. Length only; content never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_oauth_callback_invalid_code(length: i32) -> i32 {
    b(length == 0 || length > 16384)
}

/// OAuth confirmation missing: 1 throw. Strict mode requires ok true;
/// lenient mode only rejects an explicit ok false.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_oauth_confirm_code(strict: bool, ok_is_true: bool, ok_is_false: bool) -> i32 {
    if strict {
        b(!ok_is_true)
    } else {
        b(ok_is_false)
    }
}

/// Endpoint only here, direct-config row: 1 only here.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_endpoint_direct_code(any_direct_current: bool) -> i32 {
    b(any_direct_current)
}

/// Endpoint only here, named rows: 1 only here.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_endpoint_named_code(has_named: bool, address_empty: bool, every_same: bool) -> i32 {
    b(has_named && !address_empty && !every_same)
}

/// Endpoint only here, custom entry: 1 only here.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_endpoint_custom_code(own_empty: bool, every_same: bool) -> i32 {
    b(own_empty || !every_same)
}

/// Endpoint only here, reviewed standard address: 1 only here.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_endpoint_standard_code(standard_is_true: bool) -> i32 {
    b(!standard_is_true)
}

/// Explicit model options cache fresh: 1 reuse the known answer.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_explicit_options_cache_code(
    has_known: bool,
    has_checked_at: bool,
    age_ms: i64,
    ttl_ms: i64,
) -> i32 {
    b(has_known && has_checked_at && age_ms < ttl_ms)
}

/// Analytics wait seconds for a day range.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_analytics_wait_seconds(days: i32) -> i32 {
    if days <= 7 {
        25
    } else if days <= 30 {
        45
    } else {
        100
    }
}

/// Upload header filename character keep: 1 keep the character.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_upload_header_char_code(unit: i32, is_quote: bool, is_backslash: bool) -> i32 {
    b((0x20..=0x7e).contains(&unit) && !is_quote && !is_backslash)
}

/// Commit require-current: 0 proceed, 1 throw. The callback is
/// only invoked in Dart when present (guarded flag).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_commit_require_current_code(has_is_current: bool, is_current_guarded: bool) -> i32 {
    if has_is_current && !is_current_guarded {
        1
    } else {
        0
    }
}

/// Commit rollback mask: bit0 rewrite previous credentials
/// (always), bit1 save previous metadata, bit2 restore extra.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_commit_rollback_mask(
    has_is_current: bool,
    metadata_attempted: bool,
    extra_cleared: bool,
    has_restore_extra: bool,
) -> i32 {
    let mut mask = 1;
    if has_is_current && metadata_attempted {
        mask |= 2;
    }
    if extra_cleared && has_restore_extra {
        mask |= 4;
    }
    mask
}

/// Stream report-error: 0 silent, 1 latch delivered then onError.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_report_error_code(owns_stream: bool, callback_delivered: bool) -> i32 {
    if owns_stream && !callback_delivered {
        1
    } else {
        0
    }
}

/// Stream finish-body mask: bit0 set terminal+failure (first
/// wins), bit1 complete completion.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_finish_body_mask(terminal: bool, completion_completed: bool) -> i32 {
    if terminal {
        0
    } else if completion_completed {
        1
    } else {
        3
    }
}

/// Stream finally mask: bit0 clear live stream (identical only),
/// bit1 complete completion, bit2 complete settled.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_finally_mask(
    identical_live: bool,
    completion_completed: bool,
    settled_completed: bool,
) -> i32 {
    let mut mask = 0;
    if identical_live {
        mask |= 1;
    }
    if !completion_completed {
        mask |= 2;
    }
    if !settled_completed {
        mask |= 4;
    }
    mask
}

/// Live cancel mask: bit0 complete cancellation,
/// bit1 complete completion. Cancelled flag set in Dart first.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_live_cancel_mask(cancellation_completed: bool, completion_completed: bool) -> i32 {
    let mut mask = 0;
    if !cancellation_completed {
        mask |= 1;
    }
    if !completion_completed {
        mask |= 2;
    }
    mask
}

/// Cancel subscription: 0 no subscription, 1 reuse join,
/// 2 start join. Join without subscription is unreachable.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_cancel_subscription_code(has_subscription: bool, has_join_in_flight: bool) -> i32 {
    if has_join_in_flight && !has_subscription {
        -1
    } else if !has_subscription {
        0
    } else if has_join_in_flight {
        1
    } else {
        2
    }
}

/// Stream owner: 0 no live stream, 1 live stream present.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_stream_owner_code(has_live_stream: bool) -> i32 {
    if has_live_stream {
        1
    } else {
        0
    }
}

/// Saved-list entry: 0 perform now, 1 await previous tail first.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_saved_list_entry_code(has_previous_tail: bool) -> i32 {
    if has_previous_tail {
        1
    } else {
        0
    }
}

/// Saved-list finally mask: bit0 release lease (always),
/// bit1 clear tail (identical only), bit2 complete (always,
/// after bit1 so waiters see the new tail).
#[flutter_rust_bridge::frb(sync)]
pub fn cm_saved_list_finally_mask(identical_tail: bool) -> i32 {
    if identical_tail {
        7
    } else {
        5
    }
}

/// Mutation gate mask: bit0 revoke Windows toast ledger,
/// bit1 finish pending + native begin.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_mutation_gate_mask(is_windows: bool, native_supported: bool) -> i32 {
    let mut mask = 0;
    if is_windows {
        mask |= 1;
    }
    if native_supported {
        mask |= 2;
    }
    mask
}

/// Mutation finally mask: bit0 native finish (captured flag,
/// idempotent even if begin never ran), bit1 release lease.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_mutation_finally_mask(native_supported_captured: bool) -> i32 {
    if native_supported_captured {
        3
    } else {
        2
    }
}

/// Push finish: 0 skip, 1 iterate pending ends.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_push_finish_code(native_supported: bool, pending_count: i32) -> i32 {
    if pending_count < 0 {
        -1
    } else if native_supported && pending_count > 0 {
        1
    } else {
        0
    }
}

/// Credential entry: 0 cached, 1 join in-flight, 2 start fetch.
/// Values never cross; only presence flags.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_credential_entry_code(has_cached: bool, has_in_flight: bool) -> i32 {
    if has_cached {
        0
    } else if has_in_flight {
        1
    } else {
        2
    }
}

/// Import rollback mask: bit0 restore attempted credentials in reverse
/// order, bit1 restore every tailnet snapshot in reverse order, bit2
/// restore metadata (remove vs replace stays in Dart, keyed by
/// `prev_metadata_present`). Negative counts decline; order is fixed.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_import_rollback_mask(
    attempted_count: i32,
    tailnet_count: i32,
    metadata_attempted: bool,
    prev_metadata_present: bool,
) -> i32 {
    let _ = prev_metadata_present;
    if attempted_count < 0 || tailnet_count < 0 {
        -1
    } else {
        i32::from(attempted_count > 0)
            | (i32::from(tailnet_count > 0) << 1)
            | (i32::from(metadata_attempted) << 2)
    }
}

/// Model-assign body mask. Scopes: 0 auxiliary set, 1 auxiliary assign,
/// 2 main assign; outside 0..=2 declines. Bit0 include the confirm flag
/// (auxiliary always, main only when true), bit1 include reasoning
/// effort (auxiliary assign only, even when the level is null), bit2
/// include the profile.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_model_assign_mask(
    scope: i32,
    confirm: bool,
    set_reasoning: bool,
    reasoning_present: bool,
    profile_present: bool,
) -> i32 {
    let _ = reasoning_present;
    if !(0..=2).contains(&scope) {
        -1
    } else {
        i32::from(scope != 2 || confirm)
            | (i32::from(scope == 1 && set_reasoning) << 1)
            | (i32::from(profile_present) << 2)
    }
}

/// Main-model route metadata validity: 0 throw, 1 continue. String
/// flags are guarded by the current map in Dart, and the any-invalid
/// scan runs only after every earlier check passes; guarded flags
/// without their parent decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cm_main_route_valid(
    current_map: bool,
    provider_str_guarded: bool,
    model_str_guarded: bool,
    base_url_str_guarded: bool,
    endpoints_list: bool,
    any_invalid_guarded: bool,
) -> i32 {
    let prior = current_map
        && provider_str_guarded
        && model_str_guarded
        && base_url_str_guarded
        && endpoints_list;
    if ((provider_str_guarded || model_str_guarded || base_url_str_guarded) && !current_map)
        || (any_invalid_guarded && !prior)
    {
        -1
    } else if prior && !any_invalid_guarded {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn manager() {
        assert_eq!(
            cm_credentials_empty_code(true, false, false, false, true),
            1
        );
        assert_eq!(cm_credentials_empty_code(true, true, false, false, true), 0);
        assert_eq!(
            cm_decode_type_invalid_code(true, false, false, false, false, false, false, false),
            1
        );
        assert_eq!(cm_optional_trimmed_code(true, false), 1);
        assert_eq!(cm_optional_trimmed_code(true, true), 0);
        assert_eq!(cm_optional_trimmed_code(false, true), 0);
        assert_eq!(cm_optional_trimmed_code(false, false), -1);
        assert_eq!(cm_tailnet_enable_code(true, false, false), 2);
        assert_eq!(cm_resolved_token_route_code(true, false, false, true), 2);
        assert_eq!(cm_resolved_token_route_code(false, true, false, true), 1);
        assert_eq!(cm_local_label_code(true, true, true), 1);
        assert_eq!(cm_local_label_code(false, false, true), 0);
        assert_eq!(cm_local_label_code(false, true, true), 1);
        assert_eq!(cm_local_label_code(true, true, false), 2);
        assert_eq!(cm_local_label_code(false, true, false), 2);
        assert_eq!(cm_local_label_code(false, false, false), 0);
        assert_eq!(cm_local_label_code(true, false, true), -1);
        assert_eq!(cm_local_label_code(true, false, false), -1);
        assert_eq!(cm_reset_row_code(true, true, true, true), 3);
        assert_eq!(cm_blank_code(true, true), 1);
        assert_eq!(cm_blank_code(false, true), 1);
        assert_eq!(cm_blank_code(false, false), 0);
        assert_eq!(cm_blank_code(true, false), -1);
    }

    #[test]
    fn clients() {
        assert_eq!(cm_health_message_code(false, Some(401), false), 2);
        assert_eq!(cm_health_message_code(false, None, true), 5);
        assert_eq!(cm_lookup_done_code(3, 120, 50), 1);
        assert_eq!(cm_lookup_done_code(2, 150, 50), 0);
        assert_eq!(cm_pin_error_code(400, false, true), 2);
        assert_eq!(cm_pin_error_code(404, true, true), -1);
        assert_eq!(cm_delete_session_code(404), 0);
        assert_eq!(cm_approval_conflict_code(409, true, false), 1);
        assert_eq!(cm_approval_conflict_code(409, true, true), -1);
        assert_eq!(cm_chat_append_code(false, false, true), 1);
        assert_eq!(cm_stream_done_code(true, true, false), 1);
        assert_eq!(cm_auth_route_code(false, false, true, true), 2);
        assert_eq!(cm_retry_401_code(401, false, true), 0);
        assert_eq!(cm_workspace_route_invalid_code(1, true), 1);
        assert_eq!(cm_workspace_route_invalid_code(2, false), 0);
        assert_eq!(cm_workspace_route_invalid_code(0, true), -1);
        assert_eq!(cm_chat_role_code(true, true), -1);
        assert_eq!(cm_managed_ssh_invalid_code(4, true), -1);
        assert_eq!(cm_managed_ssh_invalid_code(3, true), 1);
        assert_eq!(
            cm_webapp_invalid_code(true, true, 0, false, 1, false, false, true, false),
            0
        );
        assert_eq!(
            cm_webapp_invalid_code(false, false, 0, false, 1, false, false, true, false),
            -1
        );
        assert_eq!(
            cm_archived_window_plan(true, 0, 100, 100, 150),
            vec![200, 1]
        );
        assert_eq!(
            cm_oauth_unavailable_code(false, false, false, false, false, false),
            1
        );
        assert_eq!(
            cm_oauth_unavailable_code(false, true, false, false, false, false),
            0
        );
        assert_eq!(
            cm_oauth_unavailable_code(true, false, false, false, false, false),
            2
        );
        assert_eq!(
            cm_oauth_unavailable_code(true, false, true, false, false, false),
            0
        );
        // Auth/proxied never cures plain http on a remote host.
        assert_eq!(
            cm_oauth_unavailable_code(false, false, true, true, true, true),
            1
        );
        assert_eq!(cm_oauth_id_valid_code(5, true), 1);
        assert_eq!(cm_oauth_id_valid_code(3, false), 0);
        assert_eq!(cm_oauth_id_valid_code(0, true), 0);
        assert_eq!(cm_oauth_id_valid_code(256, true), 1);
        assert_eq!(cm_oauth_id_valid_code(257, false), 0);
        assert_eq!(cm_oauth_id_valid_code(257, true), -1);
        assert_eq!(cm_oauth_id_valid_code(-1, false), -1);
        assert_eq!(cm_analytics_wait_seconds(90), 100);
    }

    #[test]
    fn wake_cm_lifecycle_plans() {
        for bits in 0..16 {
            let b = |i: u32| bits & (1 << i) != 0;
            assert_eq!(
                cm_commit_rollback_mask(b(0), b(1), b(2), b(3)),
                1 + if b(0) && b(1) { 2 } else { 0 } + if b(2) && b(3) { 4 } else { 0 }
            );
            assert_eq!(
                cm_stream_finally_mask(b(0), b(1), b(2)),
                (b(0) as i32) + if b(1) { 0 } else { 2 } + if b(2) { 0 } else { 4 }
            );
        }
        for bits in 0..4 {
            let b = |i: u32| bits & (1 << i) != 0;
            assert_eq!(
                cm_commit_require_current_code(b(0), b(1)),
                if b(0) && !b(1) { 1 } else { 0 }
            );
            assert_eq!(
                cm_stream_report_error_code(b(0), b(1)),
                if b(0) && !b(1) { 1 } else { 0 }
            );
            assert_eq!(
                cm_stream_finish_body_mask(b(0), b(1)),
                if b(0) { 0 } else if b(1) { 1 } else { 3 }
            );
            assert_eq!(
                cm_live_cancel_mask(b(0), b(1)),
                if b(0) { 0 } else { 1 } + if b(1) { 0 } else { 2 }
            );
            assert_eq!(
                cm_cancel_subscription_code(b(0), b(1)),
                if b(1) && !b(0) {
                    -1
                } else if !b(0) {
                    0
                } else if b(1) {
                    1
                } else {
                    2
                }
            );
            assert_eq!(
                cm_mutation_gate_mask(b(0), b(1)),
                (b(0) as i32) + if b(1) { 2 } else { 0 }
            );
            assert_eq!(
                cm_credential_entry_code(b(0), b(1)),
                if b(0) { 0 } else if b(1) { 1 } else { 2 }
            );
        }
        assert_eq!(cm_stream_owner_code(true), 1);
        assert_eq!(cm_stream_owner_code(false), 0);
        assert_eq!(cm_saved_list_entry_code(true), 1);
        assert_eq!(cm_saved_list_entry_code(false), 0);
        assert_eq!(cm_saved_list_finally_mask(true), 7);
        assert_eq!(cm_saved_list_finally_mask(false), 5);
        assert_eq!(cm_mutation_finally_mask(true), 3);
        assert_eq!(cm_mutation_finally_mask(false), 2);
        assert_eq!(cm_push_finish_code(true, 2), 1);
        assert_eq!(cm_push_finish_code(true, 0), 0);
        assert_eq!(cm_push_finish_code(false, 2), 0);
        assert_eq!(cm_push_finish_code(true, -1), -1);
    }

    #[test]
    fn import_model_route_plans_brute_force() {
        for bits in 0..4u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            for attempted in [-2, -1, 0, 1, 2, 256, i32::MAX] {
                for tailnet in [-1, 0, 1, 64, i32::MAX] {
                    // Dart: attempted reversed, tailnet all, metadata last.
                    let want = if attempted < 0 || tailnet < 0 {
                        -1
                    } else {
                        i32::from(attempted > 0)
                            | (i32::from(tailnet > 0) << 1)
                            | (i32::from(b(0)) << 2)
                    };
                    assert_eq!(
                        cm_import_rollback_mask(attempted, tailnet, b(0), b(1)),
                        want
                    );
                }
            }
        }
        for scope in -2..=4 {
            for bits in 0..16u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                // Dart bodies: aux confirm always, main only true;
                // reasoning only on aux assign; profile when present.
                let want = if !(0..=2).contains(&scope) {
                    -1
                } else {
                    i32::from(scope != 2 || b(0))
                        | (i32::from(scope == 1 && b(1)) << 1)
                        | (i32::from(b(3)) << 2)
                };
                assert_eq!(
                    cm_model_assign_mask(scope, b(0), b(1), b(2), b(3)),
                    want
                );
            }
        }
        for bits in 0..64u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            let prior = b(0) && b(1) && b(2) && b(3) && b(4);
            // Dart: throw unless every type check passes and no row invalid.
            let want = if ((b(1) || b(2) || b(3)) && !b(0)) || (b(5) && !prior) {
                -1
            } else if prior && !b(5) {
                1
            } else {
                0
            };
            assert_eq!(
                cm_main_route_valid(b(0), b(1), b(2), b(3), b(4), b(5)),
                want
            );
        }
    }
}

// CM2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_txn_entry_plan(
    has_previous: bool,
    previous_is_list: bool,
    row_count: i64,
    queued_edit: bool,
) -> i32 {
    let _ = queued_edit;
    if row_count < 0 {
        -1
    } else if !previous_is_list && row_count > 0 {
        2
    } else if has_previous {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_import_plan(
    replace_existing: bool,
    has_local_device_row: bool,
    has_remote_row: bool,
    current_count: i64,
    incoming_count: i64,
) -> i32 {
    let _ = (has_local_device_row, has_remote_row);
    if current_count < 0 || incoming_count < 0 {
        return -1;
    }
    1 | 2 | 4 | 8 | (if replace_existing { 16 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_import_rollback_plan(
    creds_written: bool,
    tailnet_cleared: bool,
    metadata_saved: bool,
    restore_ok: bool,
) -> i32 {
    let _ = restore_ok;
    (if creds_written { 1 } else { 0 })
        | (if tailnet_cleared { 2 } else { 0 })
        | (if metadata_saved { 4 } else { 0 })
        | 8
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_save_single_plan(
    reject_code: i64,
    exists_same_dashboard: bool,
    index_found: bool,
    has_tailnet_snapshot: bool,
) -> i32 {
    let _ = has_tailnet_snapshot;
    if !(0..=1).contains(&reject_code) {
        -1
    } else if reject_code == 1 {
        0
    } else if index_found {
        1
    } else if exists_same_dashboard {
        3
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_delete_plan(
    index_found: bool,
    other_uses_dashboard: bool,
    has_browser_session: bool,
    has_cert: bool,
) -> i32 {
    (if index_found { 1 } else { 0 })
        | (if index_found && has_browser_session && !other_uses_dashboard {
            2
        } else {
            0
        })
        | (if has_cert { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_reset_plan(
    metadata_is_list: bool,
    recoverable_ids: i64,
    native_push: bool,
    had_cert: bool,
    metadata_removed: bool,
    verified_gone: bool,
) -> i32 {
    let _ = metadata_is_list;
    if recoverable_ids < 0 {
        return -1;
    }
    (if native_push { 1 } else { 0 })
        | 2
        | (if had_cert && metadata_removed && verified_gone {
            4
        } else {
            0
        })
        | (if metadata_removed && !verified_gone {
            8
        } else {
            0
        })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_reset_rollback_plan(
    delete_ack_failed: bool,
    creds_deleted_count: i64,
    metadata_restored: bool,
    json_same: bool,
) -> i32 {
    let _ = (delete_ack_failed, json_same);
    if creds_deleted_count < 0 {
        return -1;
    }
    (if creds_deleted_count > 0 { 1 } else { 0 }) | (if metadata_restored { 0 } else { 2 }) | 4
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_mutation_plan(same_id_queued: bool, barrier_held: bool, observer_present: bool) -> i32 {
    let _ = observer_present;
    if barrier_held || same_id_queued {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_hydrate_plan(
    has_cached_creds: bool,
    legacy_cert_password: bool,
    metadata_corrupt: bool,
) -> i32 {
    if metadata_corrupt {
        3
    } else if legacy_cert_password {
        2
    } else if has_cached_creds {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_refresh_creds_plan(
    found: bool,
    has_encoded: bool,
    decode_ok: bool,
    changed: bool,
) -> i32 {
    if !found {
        0
    } else if has_encoded && !decode_ok {
        2
    } else if changed {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_fleet_plan(found: bool, epoch_same: bool, enabled: bool, already_enabled: bool) -> i32 {
    if !found || !epoch_same {
        0
    } else if enabled == already_enabled {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_tailnet_update_plan(
    found: bool,
    enabled_changed: bool,
    has_snapshot: bool,
    close_ok: bool,
) -> i32 {
    let _ = has_snapshot;
    (if found { 1 } else { 0 })
        | (if enabled_changed { 2 } else { 0 })
        | (if found { 4 } else { 0 })
        | (if close_ok { 0 } else { 8 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_health_plan(
    status_code: i64,
    has_body: bool,
    timeout: bool,
    auth_rejected: bool,
) -> i32 {
    let _ = has_body;
    if !(100..=599).contains(&status_code) {
        -1
    } else if timeout {
        3
    } else if auth_rejected || status_code == 401 || status_code == 403 {
        2
    } else if status_code == 200 {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_sessions_page_plan(
    has_cursor: bool,
    page_full: bool,
    total_known: bool,
    archived: bool,
) -> i32 {
    let _ = archived;
    (if page_full && !total_known { 1 } else { 0 })
        | (if page_full { 2 } else { 0 })
        | (if !page_full && !has_cursor { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_session_mutate_plan(found: bool, status_code: i64, already_state: bool) -> i32 {
    if !(100..=599).contains(&status_code) {
        -1
    } else if !found && status_code == 404 {
        3
    } else if !found {
        0
    } else if already_state {
        2
    } else if (200..300).contains(&status_code) {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_stream_cancel_plan(
    has_sub: bool,
    settled: bool,
    cancelling: bool,
    has_active: bool,
) -> i32 {
    (if has_sub && !cancelling { 1 } else { 0 })
        | (if cancelling { 2 } else { 0 })
        | (if has_active && !settled { 4 } else { 0 })
        | (if settled { 8 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_auth_retry_plan(
    status_code: i64,
    retried: bool,
    has_cookie: bool,
    has_token: bool,
    generation_same: bool,
) -> i32 {
    if status_code != 401 || retried {
        0
    } else if has_cookie {
        1
    } else if has_token {
        2
    } else {
        let _ = generation_same;
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cm2_upload_download_plan(
    status_code: i64,
    size_known: bool,
    over_limit: bool,
    has_file: bool,
) -> i32 {
    if !(100..=599).contains(&status_code) {
        -1
    } else if over_limit {
        1
    } else if status_code != 200 {
        2
    } else if size_known && !has_file {
        3
    } else {
        0
    }
}
#[cfg(test)]
mod cm2_batch_tests {
    use super::*;
    #[test]
    fn cm2_plans_match_spec() {
        assert_eq!(cm2_txn_entry_plan(false, true, 0, false), 0);
        assert_eq!(cm2_txn_entry_plan(true, true, 2, true), 1);
        assert_eq!(cm2_txn_entry_plan(true, false, 2, false), 2);
        assert_eq!(cm2_txn_entry_plan(false, true, -1, false), -1);
        assert_eq!(cm2_import_plan(true, true, true, 2, 1), 31);
        assert_eq!(cm2_import_plan(false, false, true, 0, 1), 15);
        assert_eq!(cm2_import_plan(false, false, true, -1, 1), -1);
        assert_eq!(cm2_import_rollback_plan(true, true, true, true), 15);
        assert_eq!(cm2_import_rollback_plan(false, false, false, false), 8);
        assert_eq!(cm2_save_single_plan(1, false, false, false), 0);
        assert_eq!(cm2_save_single_plan(0, true, true, false), 1);
        assert_eq!(cm2_save_single_plan(0, false, false, false), 2);
        assert_eq!(cm2_save_single_plan(0, true, false, false), 3);
        assert_eq!(cm2_save_single_plan(2, false, false, false), -1);
        assert_eq!(cm2_delete_plan(true, false, true, true), 7);
        assert_eq!(cm2_delete_plan(true, true, true, false), 1);
        assert_eq!(cm2_delete_plan(false, false, false, false), 0);
        assert_eq!(cm2_reset_plan(true, 2, true, true, true, true), 7);
        assert_eq!(cm2_reset_plan(false, 0, false, false, true, false), 10);
        assert_eq!(cm2_reset_plan(true, -1, false, false, false, false), -1);
        assert_eq!(cm2_reset_rollback_plan(true, 2, false, false), 7);
        assert_eq!(cm2_reset_rollback_plan(false, 0, true, true), 4);
        assert_eq!(cm2_reset_rollback_plan(false, -1, true, true), -1);
        assert_eq!(cm2_mutation_plan(false, false, false), 0);
        assert_eq!(cm2_mutation_plan(true, true, true), 1);
        assert_eq!(cm2_hydrate_plan(false, false, false), 0);
        assert_eq!(cm2_hydrate_plan(true, false, false), 1);
        assert_eq!(cm2_hydrate_plan(true, true, false), 2);
        assert_eq!(cm2_hydrate_plan(true, true, true), 3);
        assert_eq!(cm2_refresh_creds_plan(false, false, false, false), 0);
        assert_eq!(cm2_refresh_creds_plan(true, true, true, true), 1);
        assert_eq!(cm2_refresh_creds_plan(true, true, false, true), 2);
        assert_eq!(cm2_fleet_plan(false, true, true, false), 0);
        assert_eq!(cm2_fleet_plan(true, false, true, false), 0);
        assert_eq!(cm2_fleet_plan(true, true, true, false), 1);
        assert_eq!(cm2_fleet_plan(true, true, true, true), 2);
        assert_eq!(cm2_tailnet_update_plan(true, true, true, true), 7);
        assert_eq!(cm2_tailnet_update_plan(false, false, false, false), 8);
        assert_eq!(cm2_health_plan(200, true, false, false), 0);
        assert_eq!(cm2_health_plan(500, true, false, false), 1);
        assert_eq!(cm2_health_plan(401, true, false, false), 2);
        assert_eq!(cm2_health_plan(200, false, true, false), 3);
        assert_eq!(cm2_health_plan(99, false, false, false), -1);
        assert_eq!(cm2_sessions_page_plan(false, true, false, false), 3);
        assert_eq!(cm2_sessions_page_plan(true, true, true, false), 2);
        assert_eq!(cm2_sessions_page_plan(false, false, false, false), 4);
        assert_eq!(cm2_session_mutate_plan(true, 500, false), 0);
        assert_eq!(cm2_session_mutate_plan(true, 200, false), 1);
        assert_eq!(cm2_session_mutate_plan(true, 200, true), 2);
        assert_eq!(cm2_session_mutate_plan(false, 404, false), 3);
        assert_eq!(cm2_session_mutate_plan(true, 99, false), -1);
        assert_eq!(cm2_stream_cancel_plan(true, false, false, true), 5);
        assert_eq!(cm2_stream_cancel_plan(true, false, true, true), 6);
        assert_eq!(cm2_stream_cancel_plan(false, true, false, false), 8);
        assert_eq!(cm2_auth_retry_plan(200, false, true, false, true), 0);
        assert_eq!(cm2_auth_retry_plan(401, false, true, false, true), 1);
        assert_eq!(cm2_auth_retry_plan(401, false, false, true, true), 2);
        assert_eq!(cm2_auth_retry_plan(401, false, false, false, true), 3);
        assert_eq!(cm2_auth_retry_plan(401, true, true, false, true), 0);
        assert_eq!(cm2_upload_download_plan(200, true, false, true), 0);
        assert_eq!(cm2_upload_download_plan(200, true, true, true), 1);
        assert_eq!(cm2_upload_download_plan(500, false, false, true), 2);
        assert_eq!(cm2_upload_download_plan(200, true, false, false), 3);
        assert_eq!(cm2_upload_download_plan(99, false, false, true), -1);
    }
}
