//! Gateway approval choice safety plan.
//!
//! Event decoding, request objects and the Dart original stay in Dart.
//! Choice codes: 0 once, 1 session, 2 always, 3 deny.

fn choice_code(raw: &str) -> Option<i32> {
    match raw {
        "once" => Some(0),
        "session" => Some(1),
        "always" => Some(2),
        "deny" => Some(3),
        _ => None,
    }
}

/// Approval plan as [allow_permanent flag, choice codes...]. Raw choice
/// strings are the Dart `toString()` of each wire entry, so non-string
/// entries simply never match. Smart-denied approvals keep only once
/// and deny; a permanent choice is dropped when not allowed; deny is
/// always present.
#[flutter_rust_bridge::frb(sync)]
pub fn approval_choices_plan(
    raw_choices: Vec<String>,
    smart_denied: bool,
    allow_permanent_not_false: bool,
) -> Vec<i32> {
    let allow_permanent = allow_permanent_not_false && !smart_denied;
    let mut parsed: Vec<i32> = Vec::new();
    for raw in &raw_choices {
        if let Some(code) = choice_code(raw) {
            if !parsed.contains(&code) {
                parsed.push(code);
            }
        }
    }
    let mut choices: Vec<i32> = if parsed.is_empty() {
        if smart_denied {
            vec![0, 3]
        } else if allow_permanent {
            vec![0, 1, 2, 3]
        } else {
            vec![0, 1, 3]
        }
    } else {
        parsed
            .into_iter()
            .filter(|code| {
                if smart_denied {
                    *code == 0 || *code == 3
                } else {
                    allow_permanent || *code != 2
                }
            })
            .collect()
    };
    if !choices.contains(&3) {
        choices.push(3);
    }
    let mut plan = vec![i32::from(allow_permanent)];
    plan.extend(choices);
    plan
}

/// Approval kind code: 0 command, 1 access, 2 network. Anything else,
/// including the empty sentinel for a non-string wire value, is command.
#[flutter_rust_bridge::frb(sync)]
pub fn approval_kind_code(kind: String) -> i32 {
    match kind.as_str() {
        "access" => 1,
        "network" => 2,
        _ => 0,
    }
}

/// Folder access code: 0 null, 1 read, 2 read_write.
#[flutter_rust_bridge::frb(sync)]
pub fn approval_folder_access_code(access: String) -> i32 {
    match access.as_str() {
        "read" => 1,
        "read_write" => 2,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw(values: &[&str]) -> Vec<String> {
        values.iter().map(|v| v.to_string()).collect()
    }

    #[test]
    fn choices_plan() {
        assert_eq!(approval_choices_plan(raw(&[]), false, true), vec![1, 0, 1, 2, 3]);
        assert_eq!(approval_choices_plan(raw(&[]), false, false), vec![0, 0, 1, 3]);
        assert_eq!(approval_choices_plan(raw(&[]), true, true), vec![0, 0, 3]);
        // Smart-denied strips session/always even when offered.
        assert_eq!(
            approval_choices_plan(raw(&["always", "session", "once"]), true, true),
            vec![0, 0, 3]
        );
        // Permanent dropped when not allowed; deny appended; dedupe.
        assert_eq!(
            approval_choices_plan(raw(&["always", "once", "once"]), false, false),
            vec![0, 0, 3]
        );
        // Unknown entries ignored; all-unknown falls back to defaults.
        assert_eq!(
            approval_choices_plan(raw(&["bogus", "1"]), false, true),
            vec![1, 0, 1, 2, 3]
        );
        assert_eq!(
            approval_choices_plan(raw(&["session"]), false, true),
            vec![1, 1, 3]
        );
    }

    #[test]
    fn kind_and_access_codes() {
        assert_eq!(approval_kind_code("access".into()), 1);
        assert_eq!(approval_kind_code("network".into()), 2);
        assert_eq!(approval_kind_code("command".into()), 0);
        assert_eq!(approval_kind_code(String::new()), 0);
        assert_eq!(approval_folder_access_code("read".into()), 1);
        assert_eq!(approval_folder_access_code("read_write".into()), 2);
        assert_eq!(approval_folder_access_code("write".into()), 0);
    }
}
