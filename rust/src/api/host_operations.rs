//! Host update, memory-layout and delivery-target decisions.
//!
//! Dart keeps the receipt/layout objects and the original
//! logic as fallback. Plans encode validity so Dart keeps
//! throwing its own FormatException.

/// 1 when an in-place host update may start: the gateway's
/// own git install, able to apply, not held, update ready.
#[flutter_rust_bridge::frb(sync)]
pub fn host_may_start_code(
    install_method: String,
    can_apply: bool,
    held: bool,
    update_available: bool,
) -> i32 {
    i32::from(
        install_method == "git" && can_apply && !held && update_available,
    )
}

/// Verdict code matching the Dart enum order: 0 pending,
/// 1 success, 2 partial, 3 failed, 4 refused, 5 unknown.
/// A missing or foreign receipt never promotes to success.
#[flutter_rust_bridge::frb(sync)]
pub fn host_verdict_code(
    action_id: String,
    running: bool,
    receipt_action_id: Option<String>,
    outcome: String,
    followups: i32,
) -> i32 {
    if receipt_action_id.as_deref() != Some(action_id.as_str()) {
        return if running { 0 } else { 5 };
    }
    match outcome.as_str() {
        "running" => 0,
        "success" => {
            if followups > 0 {
                2
            } else {
                1
            }
        }
        "partial" => 2,
        "failed" => 3,
        "refused" => 4,
        _ => 5,
    }
}

const ZOOMS: [f64; 5] = [1.0, 1.5, 2.0, 3.0, 4.0];
const KINDS: [&str; 3] = ["all", "skill", "memory"];

/// ["1", code] for a valid layout, ["0"] when Dart must
/// throw. Zoom formats with one decimal like Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_encode_plan(
    zoom: f64,
    playback: i32,
    kind: String,
    pinned_only: bool,
) -> Vec<String> {
    if !ZOOMS.contains(&zoom)
        || !(0..=1000).contains(&playback)
        || !KINDS.contains(&kind.as_str())
    {
        return vec!["0".to_string()];
    }
    let code = format!(
        "HML1|{zoom:.1}|{playback}|{kind}|{}",
        i32::from(pinned_only)
    );
    if code.len() > 32 {
        return vec!["0".to_string()];
    }
    vec!["1".to_string(), code]
}

/// Dart int.tryParse parity for the playback field:
/// optional sign, decimal or 0x hex, i64 range.
fn dart_int(raw: &str) -> Option<i64> {
    let (sign, rest) = match raw.strip_prefix('-') {
        Some(r) => (-1i64, r),
        None => (1, raw.strip_prefix('+').unwrap_or(raw)),
    };
    if rest.is_empty() {
        return None;
    }
    let magnitude: u64 = if let Some(hex) =
        rest.strip_prefix("0x").or_else(|| rest.strip_prefix("0X"))
    {
        if hex.is_empty() || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        u64::from_str_radix(hex, 16).ok()?
    } else {
        if !rest.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        rest.parse::<u64>().ok()?
    };
    if sign < 0 {
        if magnitude == (i64::MAX as u64) + 1 {
            Some(i64::MIN)
        } else {
            i64::try_from(magnitude).ok().map(|v| -v)
        }
    } else {
        i64::try_from(magnitude).ok()
    }
}

/// ["1", zoom, playback, kind, pinned] decoded,
/// ["0"] invalid, ["-1"] decline non-ASCII so Dart
/// length/parse semantics stay exact.
#[flutter_rust_bridge::frb(sync)]
pub fn memory_decode_plan(raw: String) -> Vec<String> {
    if !raw.is_ascii() {
        return vec!["-1".to_string()];
    }
    let invalid = || vec!["0".to_string()];
    if raw.len() > 32 || raw.contains(' ') {
        return invalid();
    }
    let parts: Vec<&str> = raw.split('|').collect();
    if parts.len() != 5 || parts[0] != "HML1" {
        return invalid();
    }
    // Dart double.tryParse accepts signs, exponents and
    // trailing dots; Rust parse covers the same shapes
    // for values that can land on a listed zoom.
    let zoom: f64 = match parts[1].parse() {
        Ok(z) => z,
        Err(_) => return invalid(),
    };
    if !ZOOMS.contains(&zoom) || !KINDS.contains(&parts[3]) {
        return invalid();
    }
    let playback = match dart_int(parts[2]) {
        Some(p) => p,
        None => return invalid(),
    };
    if parts[4] != "0" && parts[4] != "1" {
        return invalid();
    }
    vec![
        "1".to_string(),
        format!("{zoom:.1}"),
        playback.to_string(),
        parts[3].to_string(),
        parts[4].to_string(),
    ]
}

fn delivery_id_ok(id: &str) -> bool {
    let bytes = id.as_bytes();
    !bytes.is_empty()
        && bytes.len() <= 41
        && bytes[0].is_ascii_alphanumeric()
        && bytes[1..]
            .iter()
            .all(|b| b.is_ascii_alphanumeric() || *b == b'_' || *b == b'-')
}

/// ["1", joined] toggled selection, ["0"] invalid id.
/// The last remaining target stays selected; removing
/// drops only the first occurrence, like Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn toggle_delivery_plan(current: String, id: String) -> Vec<String> {
    if !delivery_id_ok(&id) {
        return vec!["0".to_string()];
    }
    let mut selected: Vec<&str> =
        current.split(',').filter(|p| !p.is_empty()).collect();
    if selected.iter().any(|p| !delivery_id_ok(p)) {
        return vec!["0".to_string()];
    }
    if let Some(at) = selected.iter().position(|p| *p == id) {
        if selected.len() > 1 {
            selected.remove(at);
        }
    } else {
        selected.push(&id);
    }
    vec!["1".to_string(), selected.join(",")]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn host_decisions() {
        assert_eq!(
            host_may_start_code("git".into(), true, false, true),
            1
        );
        assert_eq!(
            host_may_start_code("docker".into(), true, false, true),
            0
        );
        assert_eq!(host_may_start_code("git".into(), true, true, true), 0);
        assert_eq!(
            host_verdict_code("a".into(), false, None, "success".into(), 0),
            5
        );
        assert_eq!(
            host_verdict_code(
                "a".into(),
                true,
                Some("b".into()),
                "success".into(),
                0
            ),
            0
        );
        assert_eq!(
            host_verdict_code(
                "a".into(),
                false,
                Some("a".into()),
                "success".into(),
                1
            ),
            2
        );
        assert_eq!(
            host_verdict_code(
                "a".into(),
                false,
                Some("a".into()),
                "refused".into(),
                0
            ),
            4
        );
    }

    #[test]
    fn memory_and_delivery() {
        assert_eq!(
            memory_encode_plan(1.5, 250, "skill".into(), true),
            vec!["1", "HML1|1.5|250|skill|1"]
        );
        assert_eq!(memory_encode_plan(1.2, 0, "all".into(), false), vec!["0"]);
        assert_eq!(
            memory_decode_plan("HML1|1.5|250|skill|1".into()),
            vec!["1", "1.5", "250", "skill", "1"]
        );
        assert_eq!(
            memory_decode_plan("HML1|1.5|250|skill|1|Packing".into()),
            vec!["0"]
        );
        assert_eq!(memory_decode_plan("HML1|2|0x10|all|0".into())[2], "16");
        assert_eq!(
            toggle_delivery_plan("local".into(), "telegram".into()),
            vec!["1", "local,telegram"]
        );
        assert_eq!(
            toggle_delivery_plan("local".into(), "local".into()),
            vec!["1", "local"]
        );
        assert_eq!(
            toggle_delivery_plan("local,telegram".into(), "telegram".into()),
            vec!["1", "local"]
        );
        assert_eq!(toggle_delivery_plan("local".into(), "-x".into()), vec!["0"]);
    }
}
