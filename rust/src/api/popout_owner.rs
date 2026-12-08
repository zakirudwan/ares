//! Popout owner match plan.
//!
//! Proof hashing, credentials and Dart original stay
//! in Dart as fallback.

/// 1 when the connection owns the popout target,
/// 0 otherwise, -1 decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn popout_owner_match_code(
    connection_id: String,
    connection_profile: String,
    single_login: bool,
    target_connection_id: String,
    target_profile: String,
    target_next_gen: bool,
) -> i32 {
    if ![
        &connection_id,
        &connection_profile,
        &target_connection_id,
        &target_profile,
    ]
    .iter()
    .all(|s| s.is_ascii())
    {
        return -1;
    }
    (connection_id == target_connection_id
        && connection_profile == target_profile
        && (target_next_gen || single_login || target_profile.is_empty()))
        as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn popout_owner_matches_dart() {
        let m = |cp: &str, sl: bool, tp: &str, ng: bool| {
            popout_owner_match_code(
                "c1".into(),
                cp.into(),
                sl,
                "c1".into(),
                tp.into(),
                ng,
            )
        };
        assert_eq!(m("p", false, "p", true), 1);
        assert_eq!(m("p", true, "p", false), 1);
        assert_eq!(m("", false, "", false), 1);
        assert_eq!(m("p", false, "p", false), 0);
        assert_eq!(m("p", true, "q", true), 0);
        assert_eq!(m("pé", true, "pé", true), -1);
    }
}
