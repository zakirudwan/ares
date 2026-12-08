//! REST chat reply retention plans.
//!
//! Dart keeps the retained rows, display-item check, and the
//! original logic as fallback. Only id parsing and the
//! admission/reply/prefix decisions move.

/// Dart int.tryParse parity for the id strings Dart passes
/// (row id toString, empty for null): optional surrounding
/// whitespace, sign, decimal or 0x hex, i64 range.
fn parse_id(raw: &str) -> Option<i64> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }
    let (sign, rest) = match s.strip_prefix('-') {
        Some(r) => (-1i128, r),
        None => (1i128, s.strip_prefix('+').unwrap_or(s)),
    };
    let value: i128 = if let Some(hex) = rest
        .strip_prefix("0x")
        .or_else(|| rest.strip_prefix("0X"))
    {
        if hex.is_empty() || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        i128::from_str_radix(hex, 16).ok()?
    } else {
        if rest.is_empty() || !rest.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        rest.parse::<i128>().ok()?
    };
    let signed = sign * value;
    if signed < i64::MIN as i128 || signed > i64::MAX as i128 {
        return None;
    }
    Some(signed as i64)
}

/// Admission floor: max id folded from 0 when history is
/// known and every id parses, else -1 (Dart null floor).
#[flutter_rust_bridge::frb(sync)]
pub fn retention_admission_floor(ids: Vec<String>, history_known: bool) -> i64 {
    if !history_known {
        return -1;
    }
    let mut floor: i64 = 0;
    for id in &ids {
        match parse_id(id) {
            Some(value) => {
                if value > floor {
                    floor = value;
                }
            }
            None => return -1,
        }
    }
    floor
}

/// Completed-reply candidate as [index, id], or [-1, -1]:
/// last assistant/agent row whose id parses and beats the
/// floor (empty floor means no floor). Dart still verifies the
/// row builds a display item before authorising handover.
#[flutter_rust_bridge::frb(sync)]
pub fn retention_reply_plan(roles: Vec<String>, ids: Vec<String>, floor: String) -> Vec<i64> {
    let floor = parse_id(&floor).unwrap_or(-1);
    if roles.len() != ids.len() {
        return vec![-1, -1];
    }
    for index in (0..roles.len()).rev() {
        if roles[index] == "assistant" || roles[index] == "agent" {
            if let Some(id) = parse_id(&ids[index]) {
                if floor < 0 || id > floor {
                    return vec![index as i64, id];
                }
            }
            return vec![-1, -1];
        }
    }
    vec![-1, -1]
}

/// Canonical prefix indices kept ahead of the retained tail:
/// rows with a parseable id below the smallest retained id.
/// Empty when no retained row has a parseable id.
#[flutter_rust_bridge::frb(sync)]
pub fn retention_prefix_plan(canonical_ids: Vec<String>, retained_ids: Vec<String>) -> Vec<i64> {
    let mut smallest: Option<i64> = None;
    for id in &retained_ids {
        if let Some(value) = parse_id(id) {
            smallest = Some(match smallest {
                Some(current) if current <= value => current,
                _ => value,
            });
        }
    }
    let Some(smallest) = smallest else {
        return Vec::new();
    };
    canonical_ids
        .iter()
        .enumerate()
        .filter(|(_, id)| parse_id(id).is_some_and(|value| value < smallest))
        .map(|(index, _)| index as i64)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn retention_plans_match_dart() {
        assert_eq!(retention_admission_floor(v(&["3", "9", "4"]), true), 9);
        assert_eq!(retention_admission_floor(v(&["3", ""]), true), -1);
        assert_eq!(retention_admission_floor(v(&["3"]), false), -1);
        assert_eq!(retention_admission_floor(v(&[]), true), 0);
        assert_eq!(retention_admission_floor(v(&["-5"]), true), 0);
        assert_eq!(retention_admission_floor(v(&[" 0x10 "]), true), 16);
        assert_eq!(
            retention_reply_plan(v(&["user", "assistant", "tool"]), v(&["1", "7", "8"]), "3".into()),
            vec![1, 7]
        );
        assert_eq!(
            retention_reply_plan(v(&["agent"]), v(&["2"]), "3".into()),
            vec![-1, -1]
        );
        assert_eq!(
            retention_reply_plan(v(&["assistant", "assistant"]), v(&["9", "x"]), "".into()),
            vec![-1, -1]
        );
        assert_eq!(
            retention_prefix_plan(v(&["1", "x", "5", "2"]), v(&["4", "6"])),
            vec![0, 3]
        );
        assert_eq!(retention_prefix_plan(v(&["1"]), v(&["x"])), Vec::<i64>::new());
    }
}
