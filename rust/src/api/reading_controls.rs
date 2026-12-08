//! Reading-controls decisions. Dart keeps SharedPreferences, JSON maps,
//! objects and the original implementations as fallback.

/// AresTypeface index by stored name, -1 when unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn typeface_index(name: Option<String>) -> i32 {
    match name.as_deref() {
        Some("platform") => 0,
        Some("geist") => 1,
        Some("geistMono") => 2,
        Some("cinzel") => 3,
        _ => -1,
    }
}

/// TranscriptDirection index by stored name, -1 when unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn direction_index(name: Option<String>) -> i32 {
    match name.as_deref() {
        Some("automatic") => 0,
        Some("leftToRight") => 1,
        Some("rightToLeft") => 2,
        _ => -1,
    }
}

/// InlineEmbedMode index, falling back to the legacy externalEmbeds flag
/// exactly as Dart: named mode wins, true means always (1), else ask (0).
#[flutter_rust_bridge::frb(sync)]
pub fn embed_mode_index(name: Option<String>, legacy_external: bool) -> i32 {
    match name.as_deref() {
        Some("ask") => 0,
        Some("always") => 1,
        Some("off") => 2,
        _ => i32::from(legacy_external),
    }
}

/// Chat/terminal face validity: chat allows platform/geist/cinzel,
/// terminal allows platform/geistMono.
#[flutter_rust_bridge::frb(sync)]
pub fn face_choice_code(chat_index: i32, terminal_index: i32) -> i32 {
    let chat_ok = matches!(chat_index, 0 | 1 | 3);
    let terminal_ok = matches!(terminal_index, 0 | 2);
    i32::from(chat_ok && terminal_ok)
}

/// Bubble opacity clamp to [0.7, 1.0]; non-finite declines as NaN so Dart
/// keeps its original handling.
#[flutter_rust_bridge::frb(sync)]
pub fn bubble_opacity_plan(value: f64) -> f64 {
    if !value.is_finite() {
        return f64::NAN;
    }
    value.clamp(0.7, 1.0)
}

/// Embed service key: provider `^[a-z]{1,32}$` or `image:` plus host
/// `^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?$`, exactly as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn embed_service_key_code(service: String) -> i32 {
    if !service.is_empty()
        && service.len() <= 32
        && service.bytes().all(|b| b.is_ascii_lowercase())
    {
        return 1;
    }
    let Some(host) = service.strip_prefix("image:") else {
        return 0;
    };
    let bytes = host.as_bytes();
    if bytes.is_empty() || bytes.len() > 253 {
        return 0;
    }
    let edge = |b: u8| b.is_ascii_lowercase() || b.is_ascii_digit();
    if !edge(bytes[0]) || !edge(bytes[bytes.len() - 1]) {
        return 0;
    }
    i32::from(
        bytes
            .iter()
            .all(|&b| edge(b) || b == b'.' || b == b'-'),
    )
}

/// Allowed-embeds plan: indices of valid, first-seen-deduped entries,
/// trimmed to the newest 64. Ragged input declines as [-1].
#[flutter_rust_bridge::frb(sync)]
pub fn allowed_embeds_plan(services: Vec<String>, is_string: Vec<bool>) -> Vec<i32> {
    if services.len() != is_string.len() {
        return vec![-1];
    }
    let mut seen: Vec<&str> = Vec::new();
    let mut kept: Vec<i32> = Vec::new();
    for (i, service) in services.iter().enumerate() {
        if !is_string[i] || embed_service_key_code(service.clone()) == 0 {
            continue;
        }
        if seen.contains(&service.as_str()) {
            continue;
        }
        seen.push(service.as_str());
        kept.push(i as i32);
    }
    if kept.len() > 64 {
        kept.drain(..kept.len() - 64);
    }
    kept
}

/// Allow-one plan: [action] 0 already present, 1 append, 2 append and
/// drop oldest so at most 64 remain.
#[flutter_rust_bridge::frb(sync)]
pub fn allow_embed_plan(present: bool, current_len: i32) -> i32 {
    if present {
        0
    } else if current_len >= 64 {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_and_faces() {
        assert_eq!(typeface_index(Some("geistMono".into())), 2);
        assert_eq!(typeface_index(Some("nope".into())), -1);
        assert_eq!(typeface_index(None), -1);
        assert_eq!(direction_index(Some("rightToLeft".into())), 2);
        assert_eq!(embed_mode_index(Some("off".into()), true), 2);
        assert_eq!(embed_mode_index(None, true), 1);
        assert_eq!(embed_mode_index(None, false), 0);
        assert_eq!(face_choice_code(3, 2), 1);
        assert_eq!(face_choice_code(2, 2), 0);
        assert_eq!(face_choice_code(0, 1), 0);
    }

    #[test]
    fn keys_opacity_allowed() {
        assert_eq!(embed_service_key_code("youtube".into()), 1);
        assert_eq!(embed_service_key_code("YouTube".into()), 0);
        assert_eq!(embed_service_key_code("image:cdn.example.com".into()), 1);
        assert_eq!(embed_service_key_code("image:-bad.com".into()), 0);
        assert_eq!(embed_service_key_code("image:a".into()), 1);
        assert_eq!(bubble_opacity_plan(0.2), 0.7);
        assert_eq!(bubble_opacity_plan(2.0), 1.0);
        assert!(bubble_opacity_plan(f64::NAN).is_nan());
        let services: Vec<String> = ["youtube", "youtube", "BAD", "image:x.io"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        assert_eq!(
            allowed_embeds_plan(services, vec![true, true, true, true]),
            vec![0, 3]
        );
        assert_eq!(allowed_embeds_plan(vec![], vec![true]), vec![-1]);
        assert_eq!(allow_embed_plan(true, 3), 0);
        assert_eq!(allow_embed_plan(false, 64), 2);
        assert_eq!(allow_embed_plan(false, 3), 1);
    }
}
