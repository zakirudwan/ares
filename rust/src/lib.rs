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
