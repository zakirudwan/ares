//! Model picker visibility decisions from
//! `lib/core/services/model_picker_visibility.dart`.
//!
//! Preferences storage and picker UI stay Dart; Dart keeps the
//! original expressions as fallback when the native library is
//! unavailable.

/// Dart `ProviderVisibility.fromStorage`: 1 show, 2 hide, -1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_visibility_code(value: String) -> i32 {
    match value.as_str() {
        "show" => 1,
        "hide" => 2,
        _ => -1,
    }
}

/// Dart `ModelPickerVisibilityStore.identityOf`: JSON pair of the
/// connection id and the trimmed gateway profile.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_identity(connection_id: String, profile: Option<String>) -> String {
    let profile = profile.unwrap_or_default();
    serde_json::to_string(&[connection_id, profile.trim().to_string()])
        .unwrap_or_default()
}

/// Dart `ModelPickerVisibilityStore.keyFor`, including
/// `Uri.encodeComponent` percent-encoding.
#[flutter_rust_bridge::frb(sync)]
pub fn model_picker_key(identity: String) -> String {
    let mut encoded = String::new();
    for byte in identity.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'!'
            | b'~' | b'*' | b'\'' | b'(' | b')' => encoded.push(byte as char),
            _ => encoded.push_str(&format!("%{byte:02X}")),
        }
    }
    format!("model_picker_visibility.v1.{encoded}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn storage_codes_match_dart() {
        assert_eq!(model_picker_visibility_code("show".into()), 1);
        assert_eq!(model_picker_visibility_code("hide".into()), 2);
        assert_eq!(model_picker_visibility_code("automatic".into()), -1);
    }

    #[test]
    fn identity_and_key_match_dart() {
        assert_eq!(
            model_picker_identity("c1".into(), Some(" prof ".into())),
            "[\"c1\",\"prof\"]"
        );
        assert_eq!(model_picker_identity("c1".into(), None), "[\"c1\",\"\"]");
        assert_eq!(
            model_picker_key("[\"c1\",\"\"]".into()),
            "model_picker_visibility.v1.%5B%22c1%22%2C%22%22%5D"
        );
    }
}
