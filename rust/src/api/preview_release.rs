//! Preview annotation prompt and release-version plans.
//!
//! Crops, l10n and Dart originals stay in Dart as fallback.

fn dart_round(v: f64) -> i64 {
    // Dart double.round: half away from zero.
    if v >= 0.0 {
        (v + 0.5).floor() as i64
    } else {
        (v - 0.5).ceil() as i64
    }
}

/// Annotation prompt: intro line then one line per pin.
/// Rects are flattened left, top, width, height per pin.
/// None decline on non-ASCII, ragged input or non-finite rect.
#[flutter_rust_bridge::frb(sync)]
pub fn annotation_prompt_plan(
    intro: String,
    numbers: Vec<i32>,
    selectors: Vec<String>,
    notes: Vec<String>,
    rects: Vec<f64>,
) -> Option<String> {
    if !intro.is_ascii()
        || numbers.len() != selectors.len()
        || numbers.len() != notes.len()
        || rects.len() != numbers.len() * 4
        || selectors.iter().any(|s| !s.is_ascii())
        || notes.iter().any(|s| !s.is_ascii())
        || rects.iter().any(|v| !v.is_finite())
    {
        return None;
    }
    let mut out = intro;
    for i in 0..numbers.len() {
        let r = &rects[i * 4..i * 4 + 4];
        out.push_str(&format!(
            "\n#{} \u{b7} {} \u{b7} {},{} ({} \u{d7} {}): {}",
            numbers[i],
            selectors[i],
            dart_round(r[0]),
            dart_round(r[1]),
            dart_round(r[2]),
            dart_round(r[3]),
            notes[i]
        ));
    }
    Some(out)
}

fn parse_dart_int(p: &str) -> i64 {
    let t = p.trim();
    let (sign, rest) = if let Some(r) = t.strip_prefix('-') {
        (-1i64, r)
    } else if let Some(r) = t.strip_prefix('+') {
        (1i64, r)
    } else {
        (1i64, t)
    };
    let v = if let Some(hex) = rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X")) {
        i64::from_str_radix(hex, 16).ok()
    } else {
        rest.parse::<i64>().ok()
    };
    v.map(|n| sign * n).unwrap_or(0)
}

fn version_parts(v: &str) -> Vec<i64> {
    let head = v.split(['-', '+']).next().unwrap_or("");
    head.split('.').map(parse_dart_int).collect()
}

/// Sign of a minus b comparing dotted numbers, suffix ignored.
/// None decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn compare_release_versions_code(a: String, b: String) -> Option<i32> {
    if !a.is_ascii() || !b.is_ascii() {
        return None;
    }
    let x = version_parts(&a);
    let y = version_parts(&b);
    for i in 0..x.len().max(y.len()) {
        let d = x.get(i).copied().unwrap_or(0) - y.get(i).copied().unwrap_or(0);
        if d != 0 {
            return Some(d.clamp(-2147483648, 2147483647) as i32);
        }
    }
    Some(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preview_release_match_dart() {
        assert_eq!(
            annotation_prompt_plan(
                "Intro".into(),
                vec![1, 2],
                vec!["#a".into(), "#b".into()],
                vec!["hi".into(), "yo".into()],
                vec![1.5, 2.4, 10.0, 20.5, -1.5, 0.0, 3.0, 4.0],
            )
            .unwrap(),
            "Intro\n#1 \u{b7} #a \u{b7} 2,2 (10 \u{d7} 21): hi\n#2 \u{b7} #b \u{b7} -2,0 (3 \u{d7} 4): yo"
        );
        assert!(annotation_prompt_plan(
            "pé".into(),
            vec![],
            vec![],
            vec![],
            vec![]
        )
        .is_none());
        assert_eq!(compare_release_versions_code("1.1.0".into(), "1.0.9".into()), Some(1));
        assert_eq!(compare_release_versions_code("1.0".into(), "1.0.0".into()), Some(0));
        assert_eq!(
            compare_release_versions_code("1.0.0-beta".into(), "1.0.0".into()),
            Some(0)
        );
        assert_eq!(compare_release_versions_code("x.2".into(), "0.1".into()), Some(1));
        assert_eq!(compare_release_versions_code("pé".into(), "1".into()), None);
    }
}
