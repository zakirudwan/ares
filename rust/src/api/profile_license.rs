//! Profile id validation and app licence notice list plans.
//!
//! Gateway clients, asset loading, licence registry and Dart originals
//! stay in Dart.

/// Profile id code: 1 valid, 0 invalid. Exact Dart rule: not "current"
/// and matching ^[a-z0-9][a-z0-9_-]{0,63}$ (non-ASCII fails the charset).
#[flutter_rust_bridge::frb(sync)]
pub fn profile_id_code(value: String) -> i32 {
    if value == "current" || value.is_empty() || value.len() > 64 {
        return 0;
    }
    let mut chars = value.chars();
    let first = chars.next().unwrap_or(' ');
    if !(first.is_ascii_lowercase() || first.is_ascii_digit()) {
        return 0;
    }
    i32::from(chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '-'))
}

/// Licence notices as flattened [asset key, display name] pairs, in the
/// exact Dart map order.
#[flutter_rust_bridge::frb(sync)]
pub fn license_notices_plan() -> Vec<String> {
    const WEBRTC: &str = "WebRTC (webrtc-sdk 150.7871.04 Android, iOS, macOS; \
        libwebrtc m150.7871.07 Windows, Linux)";
    let pairs: &[(&str, &str)] = &[
        ("LICENSE", "Ares app (formerly Hermes Android)"),
        ("assets/fonts/OFL.txt", "Cinzel"),
        ("assets/fonts/geist/OFL.txt", "Geist and Geist Mono"),
        (
            "third_party/licenses/kyllene-MIT.txt",
            "Kyllene (NextGen design and connection model, source material)",
        ),
        (
            "third_party/embedded-push-notice.md",
            "embedded-fcm-distributor (3.1.0)",
        ),
        (
            "third_party/embedded-push-relink.md",
            "embedded-fcm-distributor (3.1.0)",
        ),
        (
            "third_party/licenses/embedded-fcm-distributor-LGPL-2.1.txt",
            "embedded-fcm-distributor (3.1.0)",
        ),
        (
            "third_party/NOTICE.md",
            "Third-party source/build materials (scope)",
        ),
        (
            "third_party/licenses/graphify-MIT.txt",
            "Graphify viewer template (source material)",
        ),
        (
            "third_party/licenses/hermes-agent-MIT.txt",
            "Hermes Agent message templates (source material)",
        ),
        (
            "third_party/licenses/flutter-BSD-3-Clause.txt",
            "Flutter iOS scaffold (source material)",
        ),
        (
            "third_party/licenses/Apache-2.0.txt",
            "Gradle wrapper (Library build material)",
        ),
        (
            "third_party/licenses/gradle-NOTICE.txt",
            "Gradle wrapper (Library build material)",
        ),
        ("third_party/webrtc/NOTICE.md", WEBRTC),
        ("third_party/licenses/webrtc-BSD-3-Clause.txt", WEBRTC),
        ("third_party/licenses/webrtc-PATENTS.txt", WEBRTC),
        (
            "third_party/licenses/webrtc-third-party-licenses.txt",
            WEBRTC,
        ),
        (
            "third_party/licenses/audioswitch-Apache-2.0.txt",
            "audioswitch (com.github.davidliu, Android)",
        ),
        (
            "third_party/licenses/flutter_webrtc-NOTICE.txt",
            "flutter_webrtc (1.6.3) NOTICE",
        ),
        ("third_party/licenses/unorm_dart-MIT.txt", "unorm_dart (0.3.3)"),
        (
            "third_party/licenses/Unicode-3.0.txt",
            "Unicode Character Database (unorm_dart 0.3.3 normalisation data)",
        ),
    ];
    pairs
        .iter()
        .flat_map(|(k, v)| [k.to_string(), v.to_string()])
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn profile_id_matches_dart() {
        assert_eq!(profile_id_code("default".into()), 1);
        assert_eq!(profile_id_code("a-1_b".into()), 1);
        assert_eq!(profile_id_code("current".into()), 0);
        assert_eq!(profile_id_code("".into()), 0);
        assert_eq!(profile_id_code("-a".into()), 0);
        assert_eq!(profile_id_code("Ab".into()), 0);
        assert_eq!(profile_id_code("é".into()), 0);
        assert_eq!(profile_id_code("a".repeat(64)), 1);
        assert_eq!(profile_id_code("a".repeat(65)), 0);
    }

    #[test]
    fn license_notices_shape() {
        let plan = license_notices_plan();
        assert_eq!(plan.len(), 42);
        assert_eq!(plan[0], "LICENSE");
        assert!(plan[27].starts_with("WebRTC (webrtc-sdk"));
    }
}
