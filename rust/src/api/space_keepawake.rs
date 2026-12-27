//! Chat space store and keep-awake policy decisions. Dart keeps
//! SharedPreferences, objects, channels and originals as fallback.

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
}
fn edge_non_ascii(s: &str) -> bool {
    let t = trim_ascii(s);
    t.chars().next().is_some_and(|c| !c.is_ascii())
        || t.chars().last().is_some_and(|c| !c.is_ascii())
}

/// ["1", trimmed name] valid, ["0"] invalid, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn space_from_json_plan(
    id_is_string: bool,
    id: String,
    name_is_string: bool,
    name: String,
    created_is_int: bool,
) -> Vec<String> {
    if name_is_string && edge_non_ascii(&name) {
        return vec!["-1".into()];
    }
    if !id_is_string
        || id.is_empty()
        || !name_is_string
        || trim_ascii(&name).is_empty()
        || !created_is_int
    {
        return vec!["0".into()];
    }
    vec!["1".into(), trim_ascii(&name).into()]
}

/// [1, latest] or [0] none, [-1] decline ragged.
#[flutter_rust_bridge::frb(sync)]
pub fn space_latest_plan(matches: Vec<bool>, started: Vec<f64>) -> Vec<f64> {
    if matches.len() != started.len() {
        return vec![-1.0];
    }
    let mut latest: Option<f64> = None;
    for (m, s) in matches.iter().zip(&started) {
        if *m && latest.is_none_or(|l| *s > l) {
            latest = Some(*s);
        }
    }
    match latest {
        Some(v) => vec![1.0, v],
        None => vec![0.0],
    }
}

/// kind 0 all, 1 unassigned, 2 space. Indices, [-1] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn space_sessions_indices(
    kind: i32,
    assigned_present: Vec<bool>,
    assigned_matches: Vec<bool>,
) -> Vec<i32> {
    if assigned_present.len() != assigned_matches.len() || !(0..=2).contains(&kind) {
        return vec![-1];
    }
    assigned_present
        .iter()
        .zip(&assigned_matches)
        .enumerate()
        .filter(|(_, (p, m))| match kind {
            0 => true,
            1 => !**p,
            _ => **m,
        })
        .map(|(i, _)| i as i32)
        .collect()
}

/// Flattened ["1", key, value, ...] keeping known string assignments,
/// ["-1"] decline ragged.
#[flutter_rust_bridge::frb(sync)]
pub fn space_assignments_plan(
    keys: Vec<String>,
    key_is_string: Vec<bool>,
    values: Vec<String>,
    value_is_string: Vec<bool>,
    known_ids: Vec<String>,
) -> Vec<String> {
    if keys.len() != key_is_string.len()
        || keys.len() != values.len()
        || keys.len() != value_is_string.len()
    {
        return vec!["-1".into()];
    }
    let mut out = vec!["1".to_string()];
    for i in 0..keys.len() {
        if key_is_string[i]
            && value_is_string[i]
            && known_ids.iter().any(|k| k == &values[i])
        {
            out.push(keys[i].clone());
            out.push(values[i].clone());
        }
    }
    out
}

/// 1 duplicate name (case-insensitive, excluding exclude_id when given),
/// 0 not, -1 decline non-ASCII (Dart Unicode lowercase stays exact).
#[flutter_rust_bridge::frb(sync)]
pub fn space_duplicate_code(
    ids: Vec<String>,
    names: Vec<String>,
    normalized: String,
    has_exclude: bool,
    exclude_id: String,
) -> i32 {
    if ids.len() != names.len() {
        return -1;
    }
    if !normalized.is_ascii() {
        return -1;
    }
    // One pass, decline precedence kept: a non-ASCII name anywhere
    // returns -1 even after a duplicate was already seen.
    let mut duplicate = false;
    for (id, name) in ids.iter().zip(&names) {
        if !name.is_ascii() {
            return -1;
        }
        if !duplicate
            && (!has_exclude || *id != exclude_id)
            && name.eq_ignore_ascii_case(&normalized)
        {
            duplicate = true;
        }
    }
    i32::from(duplicate)
}

/// Index of space id, -1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn space_index(ids: Vec<String>, target: String) -> i32 {
    ids.iter().position(|x| *x == target).map_or(-1, |i| i as i32)
}

/// ["1", normalized] ok, ["0"] invalid, ["-1"] decline non-ASCII
/// (Dart trim and UTF-16 length stay exact).
#[flutter_rust_bridge::frb(sync)]
pub fn space_normalize_plan(value: String) -> Vec<String> {
    if !value.is_ascii() {
        return vec!["-1".into()];
    }
    let normalized = trim_ascii(&value);
    if normalized.is_empty()
        || normalized.len() > 80
        || normalized.contains('\0')
        || normalized.contains('\r')
        || normalized.contains('\n')
    {
        return vec!["0".into()];
    }
    vec!["1".into(), normalized.into()]
}

/// 1 session id usable, 0 blank, -1 decline non-ASCII edge.
#[flutter_rust_bridge::frb(sync)]
pub fn space_session_id_code(session_id: String) -> i32 {
    if edge_non_ascii(&session_id) {
        return -1;
    }
    i32::from(!trim_ascii(&session_id).is_empty())
}

/// 1 space id known (or absent), 0 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn space_assign_target_code(
    ids: Vec<String>,
    has_space: bool,
    space_id: String,
) -> i32 {
    i32::from(!has_space || ids.iter().any(|x| *x == space_id))
}

/// Preference key for a connection.
#[flutter_rust_bridge::frb(sync)]
pub fn space_preference_key(connection_id: String) -> String {
    format!("chat_spaces_v1_{connection_id}")
}

/// 0 off, 1 whileWorking, 2 always; unknown or absent is off.
#[flutter_rust_bridge::frb(sync)]
pub fn keep_mode_index(has_raw: bool, raw: String) -> i32 {
    if !has_raw {
        return 0;
    }
    match raw.as_str() {
        "whileWorking" => 1,
        "always" => 2,
        _ => 0,
    }
}

/// Stable stored name, "" decline unknown index.
#[flutter_rust_bridge::frb(sync)]
pub fn keep_mode_name(index: i32) -> String {
    match index {
        0 => "off".into(),
        1 => "whileWorking".into(),
        2 => "always".into(),
        _ => String::new(),
    }
}

/// 1 should stay awake, 0 not, -1 decline unknown mode.
#[flutter_rust_bridge::frb(sync)]
pub fn keep_should_awake_code(
    disposed: bool,
    background: bool,
    paused: bool,
    mode_index: i32,
    working: bool,
    confirmed: bool,
) -> i32 {
    let mode_ok = match mode_index {
        0 => false,
        1 => working && confirmed,
        2 => true,
        _ => return -1,
    };
    i32::from(!disposed && !background && !paused && mode_ok)
}

/// 1 channel supported, 0 not (absent value is unsupported).
#[flutter_rust_bridge::frb(sync)]
pub fn keep_supported_code(has_value: bool, value: bool) -> i32 {
    i32::from(has_value && value)
}

/// 1 value changed, 0 same (early-return guard).
#[flutter_rust_bridge::frb(sync)]
pub fn keep_change_code(current: bool, next: bool) -> i32 {
    i32::from(current != next)
}

/// [0] no change; [1, 0] paused (confirmed cleared); [1, -1] resumed
/// (confirmed unchanged).
#[flutter_rust_bridge::frb(sync)]
pub fn keep_sleep_gate_plan(current_paused: bool, gate_paused: bool) -> Vec<i32> {
    if current_paused == gate_paused {
        vec![0]
    } else if gate_paused {
        vec![1, 0]
    } else {
        vec![1, -1]
    }
}

/// 1 reconciled applies (confirmed set), 0 ignored while paused.
#[flutter_rust_bridge::frb(sync)]
pub fn keep_reconciled_code(paused: bool) -> i32 {
    i32::from(!paused)
}

/// 1 dispose proceeds, 0 already disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn keep_dispose_code(disposed: bool) -> i32 {
    i32::from(!disposed)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn space_keepawake_decisions() {
        assert_eq!(
            space_from_json_plan(true, "a".into(), true, " Name ".into(), true),
            ["1", "Name"]
        );
        assert_eq!(
            space_from_json_plan(true, "".into(), true, "x".into(), true),
            ["0"]
        );
        assert_eq!(space_latest_plan(vec![true, false, true], vec![1.0, 9.0, 3.0]), [1.0, 3.0]);
        assert_eq!(space_latest_plan(vec![false], vec![1.0]), [0.0]);
        assert_eq!(
            space_sessions_indices(1, vec![true, false], vec![false, false]),
            [1]
        );
        assert_eq!(space_sessions_indices(2, vec![true, true], vec![false, true]), [1]);
        assert_eq!(
            space_assignments_plan(
                vec!["s1".into(), "s2".into()],
                vec![true, true],
                vec!["a".into(), "zz".into()],
                vec![true, true],
                vec!["a".into()]
            ),
            ["1", "s1", "a"]
        );
        assert_eq!(
            space_duplicate_code(
                vec!["a".into()],
                vec!["Work".into()],
                "work".into(),
                false,
                "".into()
            ),
            1
        );
        assert_eq!(
            space_duplicate_code(
                vec!["a".into()],
                vec!["Work".into()],
                "work".into(),
                true,
                "a".into()
            ),
            0
        );
        // integrate51 pins: eq_ignore_ascii_case, decline scan first.
        let dup = |ids: Vec<&str>, names: Vec<&str>, n: &str, ex: bool, xid: &str| {
            space_duplicate_code(
                ids.into_iter().map(Into::into).collect(),
                names.into_iter().map(Into::into).collect(),
                n.into(),
                ex,
                xid.into(),
            )
        };
        assert_eq!(dup(vec!["a"], vec!["Work"], "WORK", false, ""), 1);
        assert_eq!(dup(vec!["a"], vec!["Work"], "Play", false, ""), 0);
        assert_eq!(dup(vec!["a"], vec!["Work"], "work", true, "b"), 1);
        assert_eq!(dup(vec![], vec![], "x", false, ""), 0);
        assert_eq!(dup(vec!["a"], vec![""], "", false, ""), 1);
        assert_eq!(dup(vec!["a"], vec!["Work"], "Workx", false, ""), 0);
        assert_eq!(dup(vec!["a"], vec!["W0rk!"], "w0RK!", false, ""), 1);
        // Exclude id match stays case-sensitive.
        assert_eq!(dup(vec!["A"], vec!["Work"], "work", true, "a"), 1);
        assert_eq!(space_index(vec!["a".into()], "a".into()), 0);
        assert_eq!(space_normalize_plan(" Hi ".into()), ["1", "Hi"]);
        assert_eq!(space_normalize_plan("a\nb".into()), ["0"]);
        assert_eq!(space_session_id_code(" s ".into()), 1);
        assert_eq!(space_assign_target_code(vec![], false, "".into()), 1);
        assert_eq!(space_preference_key("c1".into()), "chat_spaces_v1_c1");
        assert_eq!(keep_mode_index(true, "always".into()), 2);
        assert_eq!(keep_mode_index(true, "bogus".into()), 0);
        assert_eq!(keep_mode_name(1), "whileWorking");
        assert_eq!(keep_should_awake_code(false, false, false, 1, true, true), 1);
        assert_eq!(keep_should_awake_code(false, false, false, 1, true, false), 0);
        assert_eq!(keep_should_awake_code(false, true, false, 2, false, false), 0);
        assert_eq!(keep_supported_code(false, true), 0);
        assert_eq!(keep_change_code(true, true), 0);
        assert_eq!(keep_sleep_gate_plan(false, true), [1, 0]);
        assert_eq!(keep_sleep_gate_plan(true, false), [1, -1]);
        assert_eq!(keep_reconciled_code(true), 0);
        assert_eq!(keep_dispose_code(false), 1);
    }
    #[test]
    fn space_keepawake_declines() {
        assert_eq!(
            space_from_json_plan(true, "a".into(), true, "\u{00a0}x".into(), true),
            ["-1"]
        );
        assert_eq!(space_latest_plan(vec![true], vec![]), [-1.0]);
        assert_eq!(space_sessions_indices(9, vec![], vec![]), [-1]);
        assert_eq!(
            space_assignments_plan(vec![], vec![true], vec![], vec![], vec![]),
            ["-1"]
        );
        assert_eq!(
            space_duplicate_code(vec![], vec![], "é".into(), false, "".into()),
            -1
        );
        // Ragged lengths decline.
        assert_eq!(
            space_duplicate_code(vec!["a".into()], vec![], "x".into(), false, "".into()),
            -1
        );
        // Kelvin sign U+212A is non-ASCII: decline, never ASCII-folded.
        assert_eq!(
            space_duplicate_code(
                vec!["a".into()],
                vec!["kelvin".into()],
                "\u{212A}elvin".into(),
                false,
                "".into()
            ),
            -1
        );
        // Decline scan runs before matching: duplicate first, still -1.
        assert_eq!(
            space_duplicate_code(
                vec!["a".into(), "b".into()],
                vec!["Work".into(), "\u{212A}".into()],
                "work".into(),
                false,
                "".into()
            ),
            -1
        );
        // Non-ASCII in the excluded row still declines.
        assert_eq!(
            space_duplicate_code(
                vec!["a".into()],
                vec!["é".into()],
                "x".into(),
                true,
                "a".into()
            ),
            -1
        );
        assert_eq!(space_normalize_plan("é".into()), ["-1"]);
        assert_eq!(space_session_id_code("\u{00a0}".into()), -1);
        assert_eq!(keep_mode_name(9), "");
        assert_eq!(keep_should_awake_code(false, false, false, 9, false, false), -1);
    }
}
