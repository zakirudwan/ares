//! Locale plans from `lib/core/services/voice_locale.dart` and
//! `lib/core/services/locale_preference.dart`.
//!
//! SharedPreferences, Flutter `Locale`, and the supported-locale
//! catalogue stay Dart; Dart keeps the original logic as fallback.
//! Non-ASCII input declines (empty / -1) so Dart trim semantics win.

fn ascii_only(value: &str) -> bool {
    value.bytes().all(|byte| byte.is_ascii())
}

/// Dart `sttLocaleIdFromVoiceLocale` plan: empty vec declines to
/// Dart, `[""]` means null (no voice selected), otherwise the
/// recognizer id with dashes replaced by underscores. Dart trims
/// first; ASCII trim matches for ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn stt_locale_id_plan(voice_locale: Option<String>) -> Vec<String> {
    let Some(locale) = voice_locale else {
        return vec![String::new()];
    };
    if !ascii_only(&locale) {
        return Vec::new();
    }
    let trimmed = locale.trim_matches(|c: char| c.is_ascii_whitespace() || c == '\u{b}');
    if trimmed.is_empty() {
        return vec![String::new()];
    }
    vec![trimmed.replace('-', "_")]
}

/// Dart `LocalePreference.read` plan: index of `tag` in the
/// supported language tags, -1 for no match (null), -2 declines
/// to Dart on non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn locale_supported_index(tag: Option<String>, supported_tags: Vec<String>) -> i32 {
    let Some(tag) = tag else {
        return -1;
    };
    if !ascii_only(&tag) || supported_tags.iter().any(|item| !ascii_only(item)) {
        return -2;
    }
    match supported_tags.iter().position(|item| *item == tag) {
        Some(index) => index as i32,
        None => -1,
    }
}

/// Dart `LocalePreference.name` code for a language tag:
/// 0..=13 known names in Dart switch order, -1 falls back to the
/// tag itself in Dart, -2 declines to Dart on non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn locale_name_code(tag: String) -> i32 {
    if !ascii_only(&tag) {
        return -2;
    }
    match tag.as_str() {
        "uk" => 0,
        "en" => 1,
        "de" => 2,
        "es" => 3,
        "fr" => 4,
        "ja" => 5,
        "ko" => 6,
        "pt" => 7,
        "pt-BR" => 8,
        "ru" => 9,
        "ar" => 10,
        "zh" => 11,
        "zh-Hans" => 12,
        "zh-Hant" => 13,
        "pl" => 14,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stt_locale_id_matches_dart() {
        assert_eq!(stt_locale_id_plan(None), vec![""]);
        assert_eq!(stt_locale_id_plan(Some("".into())), vec![""]);
        assert_eq!(stt_locale_id_plan(Some("   ".into())), vec![""]);
        assert_eq!(stt_locale_id_plan(Some("es-ES".into())), vec!["es_ES"]);
        assert_eq!(stt_locale_id_plan(Some("  pt-BR ".into())), vec!["pt_BR"]);
        assert_eq!(stt_locale_id_plan(Some("es_ES".into())), vec!["es_ES"]);
        assert!(stt_locale_id_plan(Some("é".into())).is_empty());
    }

    #[test]
    fn supported_index_and_name_code() {
        let tags = vec!["en".to_string(), "pt-BR".to_string()];
        assert_eq!(locale_supported_index(None, tags.clone()), -1);
        assert_eq!(locale_supported_index(Some("pt-BR".into()), tags.clone()), 1);
        assert_eq!(locale_supported_index(Some("xx".into()), tags), -1);
        assert_eq!(locale_name_code("uk".into()), 0);
        assert_eq!(locale_name_code("zh-Hant".into()), 13);
        assert_eq!(locale_name_code("pl".into()), 14);
        assert_eq!(locale_name_code("id".into()), -1);
        assert_eq!(locale_name_code("é".into()), -2);
    }
}
