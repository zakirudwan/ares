//! Persisted-turn receipt validation and cron failure classification.
//!
//! Payload maps, typed errors, l10n and Dart originals stay in Dart.

fn parse_encoded_id(raw: &str) -> Option<i64> {
    raw.strip_prefix('i')?.parse::<i64>().ok()
}

/// 1 valid receipt, 0 invalid, -1 decline so Dart decides.
/// Ids arrive type-tagged from Dart: iVALUE for ints, x otherwise,
/// so strings and doubles are never coerced here either.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn persisted_turn_wire_code(
    complete: bool,
    ids_is_list: bool,
    ids: Vec<String>,
    user: String,
    assistant: String,
    has_users: bool,
    users_is_list: bool,
    users: Vec<String>,
    has_submission: bool,
    submission_is_string: bool,
    submission: String,
) -> i32 {
    if has_submission && submission_is_string && !submission.is_ascii() {
        return -1;
    }
    if !complete || !ids_is_list || ids.len() < 2 || ids.len() > 4096 {
        return 0;
    }
    let (Some(user_id), Some(assistant_id)) =
        (parse_encoded_id(&user), parse_encoded_id(&assistant))
    else {
        return 0;
    };
    if user_id <= 0 || assistant_id <= 0 {
        return 0;
    }
    let mut rows: Vec<i64> = Vec::with_capacity(ids.len());
    let mut previous = 0i64;
    for raw in &ids {
        let Some(id) = parse_encoded_id(raw) else {
            return 0;
        };
        if id <= previous {
            return 0;
        }
        rows.push(id);
        previous = id;
    }
    if rows.first() != Some(&user_id) || rows.last() != Some(&assistant_id) {
        return 0;
    }
    if has_users {
        if !users_is_list || users.len() != 1 {
            return 0;
        }
        if parse_encoded_id(&users[0]) != Some(user_id) {
            return 0;
        }
    }
    if has_submission {
        if !submission_is_string
            || submission.is_empty()
            || submission.len() > 256
            || submission.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r'))
                != submission
            || submission
                .bytes()
                .any(|unit| unit < 32 || (127..=159).contains(&unit))
        {
            return 0;
        }
    }
    1
}

/// Cron failure code by typed-error kind and status.
/// Kind 0 dashboard http, 1 auth unavailable, 2 transport, 3 other.
/// Returns enum index 0 dashboard, 1 dashboard auth, 2 unreachable,
/// 3 unknown, matching the Dart enum order.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_failure_code(kind: i32, has_status: bool, status: i32) -> i32 {
    match kind {
        0 => match status {
            404 | 410 | 501 => 0,
            401 | 403 => 1,
            _ => 3,
        },
        1 => {
            if !has_status {
                1
            } else {
                match status {
                    404 | 410 | 501 => 0,
                    401 | 403 => 1,
                    _ => 2,
                }
            }
        }
        2 => 2,
        _ => 3,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ids(values: &[i64]) -> Vec<String> {
        values.iter().map(|v| format!("i{v}")).collect()
    }

    #[test]
    fn persisted_turn_matches_dart() {
        let ok = |ids: Vec<String>, user: &str, assistant: &str| {
            persisted_turn_wire_code(
                true,
                true,
                ids,
                user.into(),
                assistant.into(),
                false,
                false,
                vec![],
                false,
                false,
                String::new(),
            )
        };
        assert_eq!(ok(ids(&[3, 7, 9]), "i3", "i9"), 1);
        assert_eq!(ok(ids(&[3, 3, 9]), "i3", "i9"), 0);
        assert_eq!(ok(ids(&[3]), "i3", "i3"), 0);
        assert_eq!(ok(vec!["i3".into(), "x".into()], "i3", "i9"), 0);
        assert_eq!(ok(ids(&[3, 9]), "i4", "i9"), 0);
        assert_eq!(
            persisted_turn_wire_code(
                true, true, ids(&[3, 9]), "i3".into(), "i9".into(),
                true, true, ids(&[3]), true, true, " sub-1 ".into(),
            ),
            0
        );
        assert_eq!(
            persisted_turn_wire_code(
                true, true, ids(&[3, 9]), "i3".into(), "i9".into(),
                true, true, ids(&[3]), true, true, "sub-1".into(),
            ),
            1
        );
        assert_eq!(
            persisted_turn_wire_code(
                true, true, ids(&[3, 9]), "i3".into(), "i9".into(),
                false, false, vec![], true, true, "süb".into(),
            ),
            -1
        );
    }

    #[test]
    fn cron_failure_matches_dart() {
        assert_eq!(cron_failure_code(0, true, 404), 0);
        assert_eq!(cron_failure_code(0, true, 401), 1);
        assert_eq!(cron_failure_code(0, true, 500), 3);
        assert_eq!(cron_failure_code(1, false, 0), 1);
        assert_eq!(cron_failure_code(1, true, 410), 0);
        assert_eq!(cron_failure_code(1, true, 500), 2);
        assert_eq!(cron_failure_code(2, false, 0), 2);
        assert_eq!(cron_failure_code(3, false, 0), 3);
    }
}
