//! Gateway sensitive prompt fields and preview attachment notice codes.
//!
//! Payload maps, l10n strings and Dart originals stay in Dart as fallback.
//! Secret values themselves never pass through here, only prompt metadata.

/// Trimmed request id, env var and prompt for a sensitive prompt.
/// Empty vec means no request id, so Dart returns null.
/// None decline on non-ASCII so Dart trim semantics stay exact.
#[flutter_rust_bridge::frb(sync)]
pub fn sensitive_prompt_plan(
    request_id: String,
    env_var: String,
    prompt: String,
) -> Option<Vec<String>> {
    if !request_id.is_ascii() || !env_var.is_ascii() || !prompt.is_ascii() {
        return None;
    }
    let id = request_id.trim();
    if id.is_empty() {
        return Some(Vec::new());
    }
    Some(vec![
        id.to_string(),
        env_var.trim().to_string(),
        prompt.trim().to_string(),
    ])
}

/// Code for a known attachment draft diagnostic message, -1 unknown.
/// Dart maps the code to localized copy and never shows the raw message.
#[flutter_rust_bridge::frb(sync)]
pub fn preview_attachment_notice_code(message: String) -> i32 {
    match message.as_str() {
        "Preview crop exceeds its limit." => 0,
        "The selected image is empty or unreadable." => 1,
        "The selected image exceeds the 64 MiB draft budget." => 2,
        "Unsupported image format. Choose a JPEG, PNG, or WebP image." => 3,
        "The selected JPEG, PNG, or WebP image could not be decoded safely." => 4,
        "Unable to sanitize this image. Choose a valid JPEG, PNG, or WebP image." => 5,
        "You can attach up to 10 items to one Remote Gateway draft." => 6,
        "Attachments are limited to 64 MiB total per draft." => 7,
        "Generic files are limited to 16 MiB each." => 8,
        "Remote images must be sanitized before upload." => 9,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sensitive_prompt_matches_dart() {
        assert_eq!(
            sensitive_prompt_plan(" r1 ".into(), " KEY ".into(), " why ".into()).unwrap(),
            vec!["r1", "KEY", "why"]
        );
        assert_eq!(
            sensitive_prompt_plan("  ".into(), "KEY".into(), "why".into()).unwrap(),
            Vec::<String>::new()
        );
        assert!(sensitive_prompt_plan("ré".into(), "".into(), "".into()).is_none());
        assert_eq!(
            preview_attachment_notice_code("Preview crop exceeds its limit.".into()),
            0
        );
        assert_eq!(
            preview_attachment_notice_code(
                "Remote images must be sanitized before upload.".into()
            ),
            9
        );
        assert_eq!(preview_attachment_notice_code("nope".into()), -1);
    }
}
