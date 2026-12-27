mod api;
mod frb_generated;

/// Bench harness entry (example only).
pub fn bench_redact(input: String) -> String {
    api::redaction::redact_secrets_large(input)
}

/// Bench harness entries (example only).
pub fn bench_decode_sse_frames(frames: Vec<String>) -> String {
    api::sse::decode_sse_frames(frames)
}

pub fn bench_sanitize_speech(text: String) -> String {
    api::speech::sanitize_text_for_speech(text)
}

pub fn bench_extract_media(text: String) -> String {
    api::media::extract_media_candidates(text, true)
}

pub fn bench_parse_mermaid(source: String) -> String {
    api::mermaid::parse_mermaid(source)
}

pub fn bench_parse_deeplink(raw: Option<String>) -> String {
    api::deeplink::parse_hermes_deep_link(raw)
}

pub fn bench_rank_slash(input: String) -> String {
    api::slash::rank_local_slash_suggestions(input)
}

pub fn bench_gateway_bounded_event_outcome() -> i32 {
    api::gateway_bounded::gateway_bounded_event_outcome(50, 2, 1, 81, false, false, 100, 100, 20)
}

pub fn bench_detect_embed(raw: String) -> String {
    api::embeds::detect_embed(raw)
}

pub fn bench_classify_legacy(body: String) -> i32 {
    api::legacy::classify_legacy_background(body)
}

pub fn bench_draft_git_commit_message(diff: String) -> String {
    api::workspace::draft_git_commit_message(diff, String::new())
}

pub fn bench_is_safe_workspace_path(path: String) -> bool {
    api::workspace::is_safe_workspace_path(path)
}

pub fn bench_bound_index_lines(text: String) -> Option<String> {
    api::delivered::bound_index_lines(text)
}

pub fn bench_protect_lazy_quote_links(text: String) -> Option<String> {
    api::delivered::protect_lazy_quote_links(text)
}

pub async fn bench_derive_backup_key(
    passphrase: Vec<u8>,
    salt: Vec<u8>,
    iterations: u32,
) -> Vec<u8> {
    api::backup_crypto::derive_backup_key(passphrase, salt, iterations).await
}

pub fn bench_strip_tool_result_text(text: String) -> String {
    api::message_content::strip_tool_result_text(text)
}

pub fn bench_is_likely_echo(transcript: String, spoken: String) -> Option<bool> {
    api::barge_echo::is_likely_echo(transcript, spoken)
}

pub fn bench_home_digest_plan(n: usize) -> Vec<i64> {
    api::home_digest::home_digest_plan(
        vec![false; n],
        (0..n).map(|i| i % 4 == 3).collect(),
        (0..n).map(|i| 900.0 + i as f64).collect(),
        (0..n).map(|i| 800.0 + i as f64).collect(),
        vec![0.0; n],
        (0..n).map(|i| i % 17 == 0).collect(),
        (0..n).map(|i| i % 13 == 0).collect(),
        vec![false; n],
        500.0,
        500.0,
        5,
    )
}

/// Bench harness entries (example only, history row plan).
pub fn bench_cc_history_row_plan(roles: Vec<i64>, flags: Vec<i64>) -> Vec<i64> {
    api::chat_controller::cc_history_row_plan(roles, flags)
}
pub fn bench_cc_history_row_hidden(a: bool, b: bool, c: bool) -> bool {
    api::chat_controller::cc_history_row_hidden(a, b, c)
}

/// Bench harness entries (example only, chat display live-tool keep plan).
pub fn bench_cdi_live_tool_keep_plan(
    identity_match: Vec<bool>,
    tool_id_match: Vec<bool>,
) -> Vec<bool> {
    api::transcript::cdi_live_tool_keep_plan(identity_match, tool_id_match)
}

/// Bench harness entry (example only, filter resume indices).
pub fn bench_filter_resume_indices(
    ids: Vec<String>,
    titles: Vec<String>,
    previews: Vec<String>,
    query: String,
) -> Vec<i32> {
    api::composer_commands::filter_resume_indices(ids, titles, previews, query)
}

/// Bench harness entry (example only, ai choices sort plan).
pub fn bench_ai_choices_sort_plan(providers: Vec<String>, models: Vec<String>) -> Vec<i32> {
    api::model_search::ai_choices_sort_plan(providers, models)
}

/// Bench harness entry (example only, ws canonical json).
pub fn bench_ws_canonical_json(value_json: String) -> Option<String> {
    api::ws::ws_canonical_json(value_json)
}

/// Bench harness entry (example only, slash matches indices).
pub fn bench_slash_matches_indices(names: Vec<String>, query: String, limit: i32) -> Vec<i32> {
    api::slash_voice::slash_matches_indices(names, query, limit)
}

/// Bench harness entries (example only, contains ascii ci).
pub fn bench_session_search_plan(
    query: String,
    local_ids: Vec<String>,
    local_lineage_roots: Vec<String>,
    local_fields: Vec<String>,
    hit_ids: Vec<String>,
    hit_lineage_roots: Vec<String>,
) -> Vec<i32> {
    api::companion_search::session_search_plan(
        query,
        local_ids,
        local_lineage_roots,
        local_fields,
        hit_ids,
        hit_lineage_roots,
    )
}

pub fn bench_project_session_filter_plan(
    query: String,
    titles: Vec<String>,
    previews: Vec<String>,
    ids: Vec<String>,
    models: Vec<String>,
    shells: Vec<bool>,
) -> Vec<i32> {
    api::session_sources::project_session_filter_plan(query, titles, previews, ids, models, shells)
}

/// Bench harness entry (example only, fork lineage).
pub fn bench_fork_flatten_plan(fields: Vec<String>, recency: Vec<f64>) -> Vec<i32> {
    api::fork_lineage::fork_flatten_plan(fields, recency)
}

/// Bench harness entry (example only, discovery sort).
pub fn bench_discovery_sort_plan(names: Vec<String>) -> Vec<i32> {
    api::discovery_search::discovery_sort_plan(names)
}

/// Bench harness entry (example only, space duplicate).
pub fn bench_space_duplicate_code(
    ids: Vec<String>,
    names: Vec<String>,
    normalized: String,
    has_exclude: bool,
    exclude_id: String,
) -> i32 {
    api::space_keepawake::space_duplicate_code(ids, names, normalized, has_exclude, exclude_id)
}

/// Bench harness entry (example only, history merge).
pub fn bench_history_merge_plan(
    ids: Vec<f64>,
    has: Vec<bool>,
    newer_start: i32,
    has_cut: bool,
    cut_from: f64,
    cut_through: f64,
) -> Vec<i32> {
    api::history_quick::history_merge_plan(ids, has, newer_start, has_cut, cut_from, cut_through)
}

/// Bench harness entry (example only, LAN candidate targets).
pub fn bench_lan_candidate_targets(
    extra_hosts: Vec<String>,
    extra_target_ports: Vec<i32>,
    port: i32,
    extra_ports: Vec<i32>,
    hosts: Vec<String>,
) -> Vec<String> {
    api::lan_terminal::lan_candidate_targets(
        extra_hosts,
        extra_target_ports,
        port,
        extra_ports,
        hosts,
    )
}

/// Bench harness entry (example only, session sort).
pub fn bench_session_sort_plan(
    sort_code: i32,
    has_value: Vec<bool>,
    values: Vec<f64>,
    last_active: Vec<f64>,
) -> Vec<i32> {
    api::session_sort::session_sort_plan(sort_code, has_value, values, last_active)
}

/// Bench harness entry (example only, tool activity update index).
#[allow(clippy::too_many_arguments)]
pub fn bench_tool_activity_update_index(
    tool_ids: Vec<String>,
    has_tool_id: Vec<bool>,
    names: Vec<String>,
    is_terminal: Vec<bool>,
    update_tool_id: String,
    update_name: String,
    update_is_running: bool,
    event_type: String,
) -> i32 {
    api::gateway_activity::tool_activity_update_index(
        tool_ids, has_tool_id, names, is_terminal,
        update_tool_id, update_name, update_is_running, event_type,
    )
}

/// Bench harness entry (example only, wake connection index).
#[allow(clippy::too_many_arguments)]
pub fn bench_wake_connection_index_plan(
    rows: Vec<String>, from_id: String, from_host: String, from_port: i32,
    from_https: bool, from_dashboard_port: String,
    from_dashboard_prefix: String, from_desktop_gateway_url: String,
    profile: String,
) -> i32 {
    api::wake_voice::wake_connection_index_plan(
        rows, from_id, from_host, from_port, from_https,
        from_dashboard_port, from_dashboard_prefix,
        from_desktop_gateway_url, profile,
    )
}
