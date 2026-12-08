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

pub fn bench_canonical_confirmation_key(owner: String, payload: String) -> Option<String> {
    api::canonical::canonical_confirmation_key(owner, payload)
}

pub fn bench_canonical_adapt_shape(value: String) -> Option<String> {
    api::canonical::canonical_adapt_shape(
        "config.set".into(),
        "session.mutate".into(),
        Some("branch".into()),
        value,
        "\"s1\"".into(),
    )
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
