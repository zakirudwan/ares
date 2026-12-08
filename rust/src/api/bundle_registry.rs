//! Portable-profile-bundle and workspace-registry decisions. Dart keeps
//! archive bytes, gzip/tar, objects, l10n and originals as fallback;
//! non-ASCII text declines where Dart Unicode trim/length must stay exact.

fn shareable(rel: &str) -> bool {
    matches!(
        rel,
        "SOUL.md" | "config.yaml" | "profile.yaml" | "desktop.json" | "cron/jobs.json"
    ) || (rel.starts_with("skills/") && rel.ends_with(".md"))
}

/// 1 shareable, 0 not. Exact Dart `_shareable`.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_shareable_code(rel: String) -> i32 {
    i32::from(shareable(&rel))
}

/// 1 would exceed the bound (throw), 0 fits.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_bounded_code(current: f64, chunk: f64, limit: f64) -> i32 {
    i32::from(current + chunk > limit)
}

/// Member kind: 1 pax `x`, 2 global `g`, 3 link `L`/`K`, 4 dir `5`, 0 other.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_kind_code(kind: String) -> i32 {
    match kind.as_str() {
        "x" => 1,
        "g" => 2,
        "L" | "K" => 3,
        "5" => 4,
        _ => 0,
    }
}

/// PAX metadata: 1 accepted, 0 throw. Exact Dart regex over latin1 text:
/// one or more `<digits> (mtime|atime|ctime)=-?<digits>(.<digits>)?\n`.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_pax_code(size: f64, content: String) -> i32 {
    if size > 4096.0 || content.is_empty() {
        return 0;
    }
    let bytes = content.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        let start = i;
        while i < bytes.len() && bytes[i].is_ascii_digit() {
            i += 1;
        }
        if i == start || i >= bytes.len() || bytes[i] != b' ' {
            return 0;
        }
        i += 1;
        let key_ok = ["mtime=", "atime=", "ctime="].iter().any(|k| {
            if content[i..].starts_with(k) {
                i += k.len();
                true
            } else {
                false
            }
        });
        if !key_ok {
            return 0;
        }
        if i < bytes.len() && bytes[i] == b'-' {
            i += 1;
        }
        let start = i;
        while i < bytes.len() && bytes[i].is_ascii_digit() {
            i += 1;
        }
        if i == start {
            return 0;
        }
        if i < bytes.len() && bytes[i] == b'.' {
            i += 1;
            let start = i;
            while i < bytes.len() && bytes[i].is_ascii_digit() {
                i += 1;
            }
            if i == start {
                return 0;
            }
        }
        if i >= bytes.len() || bytes[i] != b'\n' {
            return 0;
        }
        i += 1;
    }
    1
}

/// Octal header field as Dart `int.tryParse(field.trim(), radix: 8)`;
/// NaN for null or non-ASCII decline (Dart fallback recomputes).
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_octal_plan(field: String) -> f64 {
    if !field.is_ascii() {
        return f64::NAN;
    }
    let trimmed = field.trim_matches(|c: char| {
        matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r')
    });
    if trimmed.is_empty() {
        return f64::NAN;
    }
    let (sign, digits) = match trimmed.as_bytes()[0] {
        b'-' => (-1i64, &trimmed[1..]),
        b'+' => (1i64, &trimmed[1..]),
        _ => (1i64, trimmed),
    };
    if digits.is_empty() || !digits.bytes().all(|b| (b'0'..=b'7').contains(&b)) {
        return f64::NAN;
    }
    match i64::from_str_radix(digits, 8) {
        Ok(v) => (sign * v) as f64,
        Err(_) => f64::NAN,
    }
}

/// Tar header checksum: bytes 148..156 counted as spaces. -1 ragged.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_header_sum(header: Vec<u8>) -> i32 {
    if header.len() != 512 {
        return -1;
    }
    header
        .iter()
        .enumerate()
        .map(|(i, b)| {
            if (148..156).contains(&i) {
                32
            } else {
                i32::from(*b)
            }
        })
        .sum()
}

fn profile_root_ok(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty()
        && b.len() <= 64
        && (b[0].is_ascii_lowercase() || b[0].is_ascii_digit())
        && b[1..]
            .iter()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_' || *c == b'-')
}

fn path_part_ok(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty()
        && (b[0].is_ascii_alphanumeric() || b[0] == b'_' || b[0] == b'-')
        && b[1..]
            .iter()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b'-'))
}

/// Member path plan: ["-1"] decline non-ASCII, ["0"] omit invalid path,
/// ["1", root, relative, accept] where accept is 1 only for regular
/// shareable members under the name/size limits. Root assignment and
/// mixed-root throw stay in Dart, before the accept check, as original.
#[flutter_rust_bridge::frb(sync)]
pub fn bundle_path_plan(name: String, kind: String, size: f64) -> Vec<String> {
    if !name.is_ascii() {
        return vec!["-1".into()];
    }
    let parts: Vec<&str> = name.split('/').collect();
    if parts.len() < 2
        || !profile_root_ok(parts[0])
        || !parts[1..].iter().all(|p| path_part_ok(p))
    {
        return vec!["0".into()];
    }
    let relative = parts[1..].join("/");
    let accept = (kind.is_empty() || kind == "0")
        && shareable(&relative)
        && name.len() < 100
        && size <= 1024.0 * 1024.0;
    vec![
        "1".into(),
        parts[0].into(),
        relative,
        if accept { "1".into() } else { "0".into() },
    ]
}

/// Workspace contribution id: 1 valid `^[a-z][a-z0-9.-]{0,95}$`, 0 not.
#[flutter_rust_bridge::frb(sync)]
pub fn registry_id_code(id: String) -> i32 {
    let b = id.as_bytes();
    i32::from(
        !b.is_empty()
            && b.len() <= 96
            && b[0].is_ascii_lowercase()
            && b[1..].iter().all(|c| {
                c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'.' || *c == b'-'
            }),
    )
}

/// Availability reason: 0 owner inactive, 1 select chat,
/// 2 ask unavailable callback, 3 no reason.
#[flutter_rust_bridge::frb(sync)]
pub fn registry_reason_code(
    current: bool,
    requires_session: bool,
    has_session: bool,
    has_unavailable: bool,
) -> i32 {
    if !current {
        0
    } else if requires_session && !has_session {
        1
    } else if has_unavailable {
        2
    } else {
        3
    }
}

/// Localized label slot: 0 terminals, 1 details, 2 copy-id,
/// 3 contributions, -1 plain label.
#[flutter_rust_bridge::frb(sync)]
pub fn registry_label_code(id: String) -> i32 {
    match id.as_str() {
        "chat.terminals" => 0,
        "chat.details" => 1,
        "chat.copy-id" => 2,
        "extensions.contributions" => 3,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundle_decisions() {
        assert_eq!(bundle_shareable_code("SOUL.md".into()), 1);
        assert_eq!(bundle_shareable_code("skills/a/b.md".into()), 1);
        assert_eq!(bundle_shareable_code("skills/.md".into()), 1);
        assert_eq!(bundle_shareable_code(".env".into()), 0);
        assert_eq!(bundle_bounded_code(10.0, 5.0, 15.0), 0);
        assert_eq!(bundle_bounded_code(10.0, 6.0, 15.0), 1);
        assert_eq!(bundle_kind_code("x".into()), 1);
        assert_eq!(bundle_kind_code("K".into()), 3);
        assert_eq!(bundle_kind_code("0".into()), 0);
        assert_eq!(bundle_pax_code(20.0, "30 mtime=1700000000.5\n".into()), 1);
        assert_eq!(
            bundle_pax_code(40.0, "30 mtime=-1\n31 atime=2\n".into()),
            1
        );
        assert_eq!(bundle_pax_code(20.0, "30 path=/etc\n".into()), 0);
        assert_eq!(bundle_pax_code(5000.0, "30 mtime=1\n".into()), 0);
        assert_eq!(bundle_pax_code(0.0, "".into()), 0);
        assert_eq!(bundle_octal_plan(" 0000644 ".into()), 420.0);
        assert_eq!(bundle_octal_plan("-10".into()), -8.0);
        assert!(bundle_octal_plan("89".into()).is_nan());
        assert!(bundle_octal_plan("".into()).is_nan());
        let mut header = vec![0u8; 512];
        header[0] = 65;
        header[148] = 57;
        assert_eq!(bundle_header_sum(header), 65 + 8 * 32);
        assert_eq!(bundle_header_sum(vec![0u8; 10]), -1);
        assert_eq!(
            bundle_path_plan("prof/SOUL.md".into(), "0".into(), 10.0),
            vec!["1", "prof", "SOUL.md", "1"]
        );
        assert_eq!(
            bundle_path_plan("prof/.env".into(), "0".into(), 10.0),
            vec!["0"]
        );
        assert_eq!(
            bundle_path_plan("prof/notes.txt".into(), "0".into(), 10.0),
            vec!["1", "prof", "notes.txt", "0"]
        );
        assert_eq!(
            bundle_path_plan("prof/skills/x.md".into(), "2".into(), 10.0)[3],
            "0"
        );
        assert_eq!(bundle_path_plan("Prof/SOUL.md".into(), "0".into(), 1.0), vec!["0"]);
        assert_eq!(
            bundle_path_plan("prof/SOUL.md".into(), "0".into(), 2_000_000.0)[3],
            "0"
        );
        assert_eq!(
            bundle_path_plan("prof/SOULé.md".into(), "0".into(), 1.0),
            vec!["-1"]
        );
    }

    #[test]
    fn registry_decisions() {
        assert_eq!(registry_id_code("chat.terminals".into()), 1);
        assert_eq!(registry_id_code("a".into()), 1);
        assert_eq!(registry_id_code("Chat".into()), 0);
        assert_eq!(registry_id_code("1chat".into()), 0);
        assert_eq!(registry_id_code("chat_id".into()), 0);
        assert_eq!(registry_reason_code(false, true, false, true), 0);
        assert_eq!(registry_reason_code(true, true, false, true), 1);
        assert_eq!(registry_reason_code(true, false, false, true), 2);
        assert_eq!(registry_reason_code(true, false, false, false), 3);
        assert_eq!(registry_label_code("chat.copy-id".into()), 2);
        assert_eq!(registry_label_code("other".into()), -1);
    }
}
