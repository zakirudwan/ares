//! Chat model override key and normalization plans.
//!
//! Dart keeps SharedPreferences and the original logic as
//! fallback. Only the preference key namespace and the
//! trim/lowercase normalization move.

const B64: &[u8; 64] =
    b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

fn base64_url_no_pad(data: &[u8]) -> String {
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for chunk in data.chunks(3) {
        let b = [
            chunk[0] as u32,
            *chunk.get(1).unwrap_or(&0) as u32,
            *chunk.get(2).unwrap_or(&0) as u32,
        ];
        let n = (b[0] << 16) | (b[1] << 8) | b[2];
        out.push(B64[(n >> 18) as usize & 63] as char);
        out.push(B64[(n >> 12) as usize & 63] as char);
        if chunk.len() > 1 {
            out.push(B64[(n >> 6) as usize & 63] as char);
        }
        if chunk.len() > 2 {
            out.push(B64[n as usize & 63] as char);
        }
    }
    out
}

/// Dart `ChatModelOverrideStore._key`: base64url of the UTF-8
/// connection identity, a NUL byte and the session id, padding
/// stripped, under the chat_model_override prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn model_override_key(
    connection_identity: String,
    session_id: String,
    field: String,
) -> String {
    let mut data = connection_identity.into_bytes();
    data.push(0);
    data.extend_from_slice(session_id.as_bytes());
    format!(
        "chat_model_override.{}.{}",
        base64_url_no_pad(&data),
        field
    )
}

fn has_non_ascii_whitespace(s: &str) -> bool {
    s.chars().any(|c| (!c.is_ascii() && c.is_whitespace()) || c == '\u{feff}')
}

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}')
}

/// Read normalization: None declines to Dart (non-ASCII
/// whitespace, where Dart trim differs), Some empty means no
/// override, otherwise provider, model and effort (effort may
/// be empty for none).
#[flutter_rust_bridge::frb(sync)]
pub fn model_override_read_plan(
    provider: Option<String>,
    model: Option<String>,
    reasoning_effort: Option<String>,
) -> Option<Vec<String>> {
    let (Some(provider), Some(model)) = (provider, model) else {
        return Some(Vec::new());
    };
    if has_non_ascii_whitespace(&provider)
        || has_non_ascii_whitespace(&model)
        || reasoning_effort
            .as_deref()
            .is_some_and(has_non_ascii_whitespace)
    {
        return None;
    }
    let provider = trim_ascii(&provider);
    let model = trim_ascii(&model);
    if provider.is_empty() || model.is_empty() {
        return Some(Vec::new());
    }
    let effort = reasoning_effort
        .as_deref()
        .map(trim_ascii)
        .unwrap_or("");
    Some(vec![
        provider.to_string(),
        model.to_string(),
        effort.to_string(),
    ])
}

/// Save normalization: None declines to Dart, Some empty means
/// provider or model missing, otherwise provider, model and
/// the lowercased effort (empty removes the stored effort).
#[flutter_rust_bridge::frb(sync)]
pub fn model_override_save_plan(
    provider: String,
    model: String,
    reasoning_effort: Option<String>,
) -> Option<Vec<String>> {
    if has_non_ascii_whitespace(&provider)
        || has_non_ascii_whitespace(&model)
        || reasoning_effort
            .as_deref()
            .is_some_and(|e| !e.is_ascii())
    {
        return None;
    }
    let provider = trim_ascii(&provider);
    let model = trim_ascii(&model);
    if provider.is_empty() || model.is_empty() {
        return Some(Vec::new());
    }
    let effort = reasoning_effort
        .as_deref()
        .map(|e| trim_ascii(e).to_ascii_lowercase())
        .unwrap_or_default();
    Some(vec![provider.to_string(), model.to_string(), effort])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn model_override_matches_dart() {
        // base64url("conn\0sess") without padding.
        assert_eq!(
            model_override_key("conn".into(), "sess".into(), "model".into()),
            "chat_model_override.Y29ubgBzZXNz.model"
        );
        assert_eq!(
            model_override_read_plan(
                Some(" p ".into()),
                Some("m".into()),
                Some(" High ".into())
            ),
            Some(vec!["p".into(), "m".into(), "High".into()])
        );
        assert_eq!(
            model_override_read_plan(Some(" ".into()), Some("m".into()), None),
            Some(Vec::new())
        );
        assert_eq!(
            model_override_read_plan(None, Some("m".into()), None),
            Some(Vec::new())
        );
        assert_eq!(
            model_override_save_plan("p".into(), "m".into(), Some(" HIGH ".into())),
            Some(vec!["p".into(), "m".into(), "high".into()])
        );
        assert_eq!(
            model_override_save_plan("".into(), "m".into(), None),
            Some(Vec::new())
        );
        assert_eq!(
            model_override_save_plan("p".into(), "m".into(), Some("é".into())),
            None
        );
    }
}
