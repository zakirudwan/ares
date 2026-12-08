//! Bot profile slug, ported from `botProfileSlug` in
//! `lib/core/services/remote_bots.dart` (Desktop's `slugifyProfileName`).
//!
//! NFC first; each letter/digit whose NFKD form without combining marks is
//! ASCII alphanumerics becomes those (`Résumé` → `resume`, `ﬁ` → `fi`);
//! any other letter/digit becomes a `u<hex>` token of its NFC code point
//! (`小` → `u5c0f`); then Desktop's slugify, at most 64 chars cut at a
//! token boundary. Dart keeps the original as fallback, so the
//! `unorm_dart` dependency can go once this has soaked.

use unicode_categories::UnicodeCategories;
use unicode_normalization::UnicodeNormalization;

fn is_letter_or_digit(c: char) -> bool {
    c.is_letter() || c.is_number()
}

fn is_mark(c: char) -> bool {
    c.is_mark()
}

/// Port of Dart `botProfileSlug`.
#[flutter_rust_bridge::frb(sync)]
pub fn bot_profile_slug(value: String) -> String {
    let nfc: String = value.nfc().collect();
    let mut folded = String::new();
    for ch in nfc.chars() {
        if is_letter_or_digit(ch) {
            let base: String = ch.nfkd().filter(|c| !is_mark(*c)).collect();
            if !base.is_empty() && base.bytes().all(|b| b.is_ascii_alphanumeric()) {
                folded.push_str(&base);
            } else {
                folded.push_str(&format!("-u{:x}-", ch as u32));
            }
        } else {
            folded.push(ch);
        }
    }
    // Collapse runs of '-'.
    let mut collapsed = String::new();
    let mut last_dash = false;
    for c in folded.chars() {
        if c == '-' {
            if last_dash {
                continue;
            }
            last_dash = true;
        } else {
            last_dash = false;
        }
        collapsed.push(c);
    }
    let lowered = collapsed.to_lowercase();
    // Desktop slugify: runs of [^a-z0-9_-] become one '-'; existing dashes
    // are kept, so `½ Bot` keeps its double dash (`ubd--bot`).
    let mut slug = String::new();
    let mut in_invalid_run = false;
    for c in lowered.chars() {
        if c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '-' {
            slug.push(c);
            in_invalid_run = false;
        } else if !in_invalid_run {
            slug.push('-');
            in_invalid_run = true;
        }
    }
    let slug = slug.trim_matches('-').to_string();
    if slug.len() <= 64 {
        return slug;
    }
    let cut = &slug[..64];
    let boundary = if slug.as_bytes()[64] == b'-' {
        64
    } else {
        cut.rfind('-').map(|i| i as i64).unwrap_or(-1) as usize
    };
    let head = if boundary > 0 && boundary <= 64 {
        &slug[..boundary]
    } else {
        cut
    };
    head.trim_end_matches('-').to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn desktop_slug_cases() {
        assert_eq!(bot_profile_slug("Résumé".into()), "resume");
        assert_eq!(bot_profile_slug("Ｂｏｔ２".into()), "bot2");
        assert_eq!(bot_profile_slug("ﬁ".into()), "fi");
        assert_eq!(bot_profile_slug("小".into()), "u5c0f");
        assert_eq!(bot_profile_slug("My Bot!".into()), "my-bot");
        assert_eq!(bot_profile_slug("--a__b--".into()), "a__b");
        assert_eq!(bot_profile_slug("".into()), "");
        assert_eq!(bot_profile_slug("Café 小 Bot".into()), "cafe--u5c0f--bot");
        // Golden cases from test/bot_profile_slug_test.dart (Desktop ids).
        assert_eq!(bot_profile_slug("Smørrebrød".into()), "sm-uf8-rrebr-uf8-d");
        assert_eq!(bot_profile_slug("Nguyễn Helper".into()), "nguyen-helper");
        assert_eq!(bot_profile_slug("½ Bot".into()), "ubd--bot");
        assert_eq!(bot_profile_slug("İstanbul ı".into()), "istanbul--u131");
        assert_eq!(bot_profile_slug("Ærø Æsir".into()), "uc6-r-uf8---uc6-sir");
        assert_eq!(bot_profile_slug("e\u{323}\u{301}x".into()), "e-x");
        assert_eq!(bot_profile_slug("___bot___".into()), "___bot___");
        assert_eq!(bot_profile_slug("Ⅻ Legion".into()), "xii-legion");
    }

    #[test]
    fn truncates_at_token_boundary() {
        let long = "word ".repeat(30);
        let slug = bot_profile_slug(long);
        assert!(slug.len() <= 64);
        assert!(!slug.ends_with('-'));
        let one = bot_profile_slug("a".repeat(100));
        assert_eq!(one.len(), 64);
    }
}
