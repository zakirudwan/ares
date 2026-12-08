//! Legacy LCM summary envelope recognition plans.
//!
//! Display only. Dart keeps the original recognition as
//! fallback and declines non-ASCII bodies so Dart Unicode
//! trim semantics stay exact.

const OBJECTIVE: &str = "[Current user objective preserved from compacted history]";

fn is_header(line: &str) -> bool {
    // Manual equivalent of the Dart header pattern:
    // [(Recent|Session Arc|Durable|Depth-N) Summary (dD, node M)]
    // with D and M decimal without leading zeros (D may be 0).
    let Some(inner) = line.strip_prefix('[').and_then(|s| s.strip_suffix(']')) else {
        return false;
    };
    let Some((label, rest)) = inner.split_once(" Summary (d") else {
        return false;
    };
    let Some((depth, rest)) = rest.split_once(", node ") else {
        return false;
    };
    let Some(node) = rest.strip_suffix(')') else {
        return false;
    };
    let depth_ok = !depth.is_empty()
        && depth.bytes().all(|b| b.is_ascii_digit())
        && (depth == "0" || !depth.starts_with('0'));
    let node_ok = !node.is_empty()
        && node.bytes().all(|b| b.is_ascii_digit())
        && !node.starts_with('0');
    if !depth_ok || !node_ok {
        return false;
    }
    let expected = match depth {
        "0" => "Recent".to_string(),
        "1" => "Session Arc".to_string(),
        "2" => "Durable".to_string(),
        other => format!("Depth-{other}"),
    };
    label == expected
}

fn is_separator(lines: &[&str], index: usize) -> bool {
    index + 2 < lines.len()
        && lines[index].is_empty()
        && lines[index + 1] == "---"
        && lines[index + 2].is_empty()
}

fn starts_known(body: &str) -> bool {
    body.starts_with("[Recent Summary (")
        || body.starts_with("[Session Arc Summary (")
        || body.starts_with("[Durable Summary (")
        || body.starts_with("[Depth-")
        || body.starts_with(&format!("{OBJECTIVE}\n"))
        || body.starts_with(&format!("{OBJECTIVE}\r\n"))
}

fn frame_start(lines: &[&str]) -> Option<usize> {
    let mut index = 0usize;
    if lines.first() == Some(&OBJECTIVE) {
        index = 2;
        while index + 3 < lines.len()
            && !(is_separator(lines, index) && is_header(lines[index + 3]))
        {
            index += 1;
        }
        index += 3;
    }
    if index >= lines.len() || !is_header(lines[index]) {
        return None;
    }
    Some(index)
}

fn matches_ascii(body: &str) -> bool {
    if !starts_known(body) {
        return false;
    }
    let normalized = body.replace("\r\n", "\n");
    let lines: Vec<&str> = normalized.split('\n').collect();
    let Some(mut index) = frame_start(&lines) else {
        return false;
    };
    let mut has_content = false;
    index += 1;
    while index < lines.len() {
        let line = lines[index];
        if line.starts_with("[Expand for details: ") && line.ends_with(']') {
            if !has_content {
                return false;
            }
            if index == lines.len() - 1 {
                return true;
            }
            if !is_separator(&lines, index + 1)
                || index + 4 >= lines.len()
                || !is_header(lines[index + 4])
            {
                return false;
            }
            index += 4;
            has_content = false;
        } else if !line.trim().is_empty() {
            has_content = true;
        }
        index += 1;
    }
    false
}

/// Envelope match plan: 1 matches, 0 does not, -1 decline
/// non-ASCII input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn legacy_lcm_matches_code(body: String) -> i32 {
    if !body.is_ascii() {
        return -1;
    }
    i32::from(matches_ascii(&body))
}

/// Split plan as [envelope, tail], empty when there is no
/// split and a single empty string to decline non-ASCII
/// input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn legacy_lcm_split_plan(body: String) -> Vec<String> {
    if !body.is_ascii() {
        return vec![String::new()];
    }
    if !starts_known(&body) || matches_ascii(&body) {
        return Vec::new();
    }
    let normalized = body.replace("\r\n", "\n");
    let lines: Vec<&str> = normalized.split('\n').collect();
    let Some(mut index) = frame_start(&lines) else {
        return Vec::new();
    };
    let mut has_content = false;
    index += 1;
    while index < lines.len() {
        let line = lines[index];
        if line.starts_with("[Expand for details: ") && line.ends_with(']') {
            if !has_content {
                return Vec::new();
            }
            if is_separator(&lines, index + 1)
                && index + 4 < lines.len()
                && is_header(lines[index + 4])
            {
                index += 4;
                has_content = false;
                index += 1;
                continue;
            }
            let envelope = lines[..=index].join("\n");
            let tail = lines[index + 1..].join("\n").trim().to_string();
            if tail.is_empty() {
                return Vec::new();
            }
            return vec![envelope, tail];
        } else if !line.trim().is_empty() {
            has_content = true;
        }
        index += 1;
    }
    Vec::new()
}

#[cfg(test)]
mod tests {
    use super::*;

    const PURE: &str = "[Recent Summary (d0, node 3)]\nbody text\n[Expand for details: x]";
    const MIXED: &str =
        "[Durable Summary (d2, node 9)]\nkept\n[Expand for details: x]\nreal tail";

    #[test]
    fn legacy_lcm_matches_dart() {
        assert_eq!(legacy_lcm_matches_code(PURE.into()), 1);
        assert_eq!(legacy_lcm_matches_code(MIXED.into()), 0);
        assert_eq!(legacy_lcm_matches_code("ordinary".into()), 0);
        assert_eq!(
            legacy_lcm_matches_code("[Recent Summary (d1, node 3)]\nx\n[Expand for details: x]".into()),
            0
        );
        assert_eq!(legacy_lcm_matches_code("caf\u{e9}".into()), -1);
        assert_eq!(legacy_lcm_split_plan(PURE.into()), Vec::<String>::new());
        let split = legacy_lcm_split_plan(MIXED.into());
        assert_eq!(split.len(), 2);
        assert_eq!(split[1], "real tail");
        assert_eq!(legacy_lcm_split_plan("caf\u{e9}".into()).len(), 1);
    }
}
