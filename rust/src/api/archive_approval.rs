//! Session lineage and approval-origin plans.
//!
//! Ledger maps, mutation barrier, binding hashes and
//! Dart originals stay in Dart as fallback.

/// 1 when two listed ids share a compression lineage,
/// 0 otherwise, -1 decline on non-ASCII. Empty root
/// strings encode null roots.
#[flutter_rust_bridge::frb(sync)]
pub fn same_session_lineage_code(
    a_id: String,
    a_root: String,
    b_id: String,
    b_root: String,
) -> i32 {
    if a_id.is_empty() || b_id.is_empty() || ![&a_id, &a_root, &b_id, &b_root]
        .iter()
        .all(|s| s.is_ascii())
    {
        return -1;
    }
    let same = a_id == b_id
        || (!a_root.is_empty() && a_root == b_id)
        || (!b_root.is_empty() && b_root == a_id)
        || (!a_root.is_empty() && a_root == b_root);
    same as i32
}

fn is_uuid(s: &str) -> bool {
    let parts: Vec<&str> = s.split('-').collect();
    parts.len() == 5
        && [8, 4, 4, 4, 12]
            .iter()
            .zip(&parts)
            .all(|(n, p)| {
                p.len() == *n
                    && p.bytes()
                        .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
            })
}

/// 1 when an approval origin mutation matches
/// uuid:(initial|uuid), 0 otherwise. Mirrors the
/// Dart anchored regex exactly.
#[flutter_rust_bridge::frb(sync)]
pub fn approval_origin_ok(mutation: String) -> i32 {
    let Some((head, tail)) = mutation.split_once(':') else {
        return 0;
    };
    (is_uuid(head) && (tail == "initial" || is_uuid(tail))) as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn archive_approval_matches_dart() {
        assert_eq!(
            same_session_lineage_code("a".into(), "".into(), "a".into(), "".into()),
            1
        );
        assert_eq!(
            same_session_lineage_code("a".into(), "r".into(), "b".into(), "r".into()),
            1
        );
        assert_eq!(
            same_session_lineage_code("a".into(), "".into(), "b".into(), "".into()),
            0
        );
        assert_eq!(
            same_session_lineage_code("a".into(), "r".into(), "r".into(), "".into()),
            1
        );
        assert_eq!(
            same_session_lineage_code("pé".into(), "".into(), "b".into(), "".into()),
            -1
        );
        let u = "01234567-89ab-cdef-0123-456789abcdef";
        assert_eq!(approval_origin_ok(format!("{u}:initial")), 1);
        assert_eq!(approval_origin_ok(format!("{u}:{u}")), 1);
        assert_eq!(approval_origin_ok(format!("{u}:Initial")), 0);
        assert_eq!(approval_origin_ok("nope".into()), 0);
        assert_eq!(
            approval_origin_ok(format!("{}:initial", u.to_uppercase())),
            0
        );
    }
}
