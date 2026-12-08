mod api;
mod frb_generated;

/// Bench harness entry (example only).
pub fn bench_redact(input: String) -> String {
    api::redaction::redact_secrets_large(input)
}
