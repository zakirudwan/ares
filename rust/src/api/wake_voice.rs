//! Wake voice profile and connection matching plans.
//!
//! Connection objects, the pending request and its clock
//! stay in Dart with the original logic as fallback. Only
//! the key normalisation and match decisions move.
//! Non-ASCII input declines so Dart Unicode trim and
//! lowercase semantics stay exact.

/// Canonical profile key, or None to decline non-ASCII
/// input. Dart passes an empty string for a null name.
#[flutter_rust_bridge::frb(sync)]
pub fn wake_profile_key_plan(name: String) -> Option<String> {
    if !name.is_ascii() {
        return None;
    }
    let value = name.trim();
    Some(if value.is_empty() {
        "default".to_string()
    } else {
        value.to_string()
    })
}

fn profile_key(name: &str) -> String {
    let value = name.trim();
    if value.is_empty() {
        "default".to_string()
    } else {
        value.to_string()
    }
}

/// Index of the saved connection reaching the wanted
/// profile on the same gateway, -1 when none matches and
/// -2 to decline. Candidate fields arrive flattened, nine
/// per row: id, profile, host, port, https flag, dashboard
/// port, dashboard prefix, desktop gateway url, and a
/// reserved empty slot. Ports arrive as decimal text so
/// null dashboard ports stay distinct from any number.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn wake_connection_index_plan(
    rows: Vec<String>,
    from_id: String,
    from_host: String,
    from_port: i32,
    from_https: bool,
    from_dashboard_port: String,
    from_dashboard_prefix: String,
    from_desktop_gateway_url: String,
    profile: String,
) -> i32 {
    let scalars = [
        &from_id,
        &from_host,
        &from_dashboard_port,
        &from_dashboard_prefix,
        &from_desktop_gateway_url,
        &profile,
    ];
    if rows.len() % 9 != 0
        || scalars.iter().any(|v| !v.is_ascii())
        || rows.iter().any(|v| !v.is_ascii())
    {
        return -2;
    }
    let wanted_trimmed = profile.trim();
    let wanted = if wanted_trimmed.is_empty() { "default" } else { wanted_trimmed };
    let from_host = from_host.trim();
    let from_port = from_port.to_string();
    for (index, row) in rows.chunks_exact(9).enumerate() {
        if row[0] == from_id {
            continue;
        }
        let row_profile = row[1].trim();
        let row_profile = if row_profile.is_empty() { "default" } else { row_profile };
        if row_profile != wanted {
            continue;
        }
        if !row[2].trim().eq_ignore_ascii_case(from_host) {
            continue;
        }
        if row[3] != from_port
            || row[4] != if from_https { "1" } else { "0" }
            || row[5] != from_dashboard_port
            || row[6] != from_dashboard_prefix
            || row[7] != from_desktop_gateway_url
        {
            continue;
        }
        return index as i32;
    }
    -1
}

/// Pending-request plan: 0 no live request for this owner,
/// 1 live without fresh-session, 2 live wanting a fresh
/// session, -1 decline non-ASCII input. Expiry is decided
/// in Dart before this is called.
#[flutter_rust_bridge::frb(sync)]
pub fn wake_pending_code(
    has_pending: bool,
    pending_connection_id: String,
    pending_profile_key: String,
    pending_fresh_session: bool,
    connection_id: String,
    profile: String,
) -> i32 {
    if [&pending_connection_id, &pending_profile_key, &connection_id, &profile]
        .iter()
        .any(|v| !v.is_ascii())
    {
        return -1;
    }
    if !has_pending
        || pending_connection_id != connection_id
        || pending_profile_key != profile_key(&profile)
    {
        return 0;
    }
    if pending_fresh_session {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: &str, profile: &str, host: &str) -> Vec<String> {
        vec![
            id.into(),
            profile.into(),
            host.into(),
            "443".into(),
            "1".into(),
            "".into(),
            "".into(),
            "".into(),
            "".into(),
        ]
    }

    #[test]
    fn wake_voice_matches_dart() {
        assert_eq!(wake_profile_key_plan("".into()), Some("default".into()));
        assert_eq!(wake_profile_key_plan(" work ".into()), Some("work".into()));
        assert_eq!(wake_profile_key_plan("caf\u{e9}".into()), None);
        let mut rows = row("a", "work", "Host");
        rows.extend(row("b", " work ", " host "));
        rows.extend(row("c", "other", "host"));
        assert_eq!(
            wake_connection_index_plan(
                rows.clone(),
                "a".into(),
                "HOST".into(),
                443,
                true,
                "".into(),
                "".into(),
                "".into(),
                "work".into(),
            ),
            1
        );
        assert_eq!(
            wake_connection_index_plan(
                rows,
                "a".into(),
                "host".into(),
                8443,
                true,
                "".into(),
                "".into(),
                "".into(),
                "work".into(),
            ),
            -1
        );
        assert_eq!(
            wake_pending_code(true, "a".into(), "default".into(), true, "a".into(), "".into()),
            2
        );
        assert_eq!(
            wake_pending_code(true, "a".into(), "work".into(), false, "a".into(), "".into()),
            0
        );
        assert_eq!(
            wake_pending_code(false, "".into(), "".into(), false, "a".into(), "".into()),
            0
        );
    }
    fn call(rows: Vec<String>, profile: &str) -> i32 {
        wake_connection_index_plan(rows, "self".into(), "Host".into(), 443, true,
            "".into(), "".into(), "".into(), profile.into())
    }

    #[test]
    fn golden_wake_connection_casing() {
        // Host case-insensitive both ways, trimmed (incl VT).
        assert_eq!(call(row("a", "work", "HOST"), "work"), 0);
        assert_eq!(call(row("a", "work", "\u{b}host\u{b}"), "work"), 0);
        assert_eq!(call(row("a", "work", "A["), "work"), -1);
        let mut r = row("a", "work", "a{");
        assert_eq!(wake_connection_index_plan(r.clone(), "self".into(), "A[".into(), 443, true,
            "".into(), "".into(), "".into(), "work".into()), -1);
        r[2] = "a[".into();
        assert_eq!(wake_connection_index_plan(r.clone(), "self".into(), "A[".into(), 443, true,
            "".into(), "".into(), "".into(), "work".into()), 0);
        // Profile case-sensitive, default only from empty.
        assert_eq!(call(row("a", "Work", "host"), "work"), -1);
        assert_eq!(call(row("a", " work ", "host"), "work"), 0);
        assert_eq!(call(row("a", "", "host"), ""), 0);
        assert_eq!(call(row("a", "Default", "host"), ""), -1);
        assert_eq!(call(row("a", "default", "host"), "  "), 0);
        // Port exact text, no integer parse.
        r = row("a", "work", "host"); r[3] = "0443".into();
        assert_eq!(call(r.clone(), "work"), -1);
        r[3] = "+443".into(); assert_eq!(call(r.clone(), "work"), -1);
        r[3] = " 443".into(); assert_eq!(call(r, "work"), -1);
    }

    #[test]
    fn golden_wake_connection_precedence() {
        // Decline -2: non-ASCII anywhere incl reserved slot, skip row, after match.
        let mut r = row("a", "work", "Host"); r[8] = "caf\u{e9}".into();
        assert_eq!(call(r, "work"), -2);
        let mut rows = row("self", "caf\u{e9}", "Host"); rows.extend(row("a", "work", "Host"));
        assert_eq!(call(rows, "work"), -2);
        let mut rows = row("a", "work", "Host"); rows.extend(row("b", "work", "caf\u{e9}"));
        assert_eq!(call(rows, "work"), -2);
        // Ragged rows decline.
        assert_eq!(call(vec!["a".into()], "work"), -2);
        // Self skip, first match wins.
        let mut rows = row("self", "work", "Host"); rows.extend(row("a", "work", "Host"));
        rows.extend(row("b", "work", "Host"));
        assert_eq!(call(rows, "work"), 1);
        // Each exact field wrong -> -1, then good row matches.
        for slot in [3usize, 4, 5, 6, 7] {
            let mut bad = row("a", "work", "Host"); bad[slot] = "x".into();
            let mut rows = bad; rows.extend(row("b", "work", "Host"));
            assert_eq!(call(rows, "work"), 1, "slot {slot}");
        }
    }
}
