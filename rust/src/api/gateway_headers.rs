//! Operator-supplied per-gateway header decisions, flag-only.
//!
//! Dart keeps the header names and values (which may carry
//! secrets), trim, the RFC 7230 token regex, the forbidden-name
//! list, CR/LF stripping, name equality, localised issue text
//! and the original logic as fallback. Only guarded boolean
//! flags and duplicate-name indexes cross into Rust: each flag
//! is computed in Dart only when the original short-circuit
//! chain reaches it, and stays false otherwise. Ragged or
//! impossible inputs decline with [-1].

fn entry_keep(
    name_empty: bool,
    name_valid: bool,
    forbidden: bool,
    value_empty: bool,
) -> Option<bool> {
    match (name_empty, name_valid, forbidden, value_empty) {
        (true, false, false, false) => Some(false),
        (false, false, false, false) => Some(false),
        (false, true, true, false) => Some(false),
        (false, true, false, true) => Some(false),
        (false, true, false, false) => Some(true),
        _ => None,
    }
}

/// Per-entry normalize plan: 0 drop, otherwise slot+1 (output
/// position, 1-based). Duplicate names (same `first_same_name`
/// group) reuse the slot of the first kept row in the group, so
/// the later value wins at the first kept position; a group
/// whose first row dropped gets its slot at the first kept row.
#[flutter_rust_bridge::frb(sync)]
pub fn normalize_headers_plan(
    name_empty: Vec<bool>,
    name_valid: Vec<bool>,
    name_forbidden: Vec<bool>,
    value_empty: Vec<bool>,
    first_same_name: Vec<i32>,
) -> Vec<i32> {
    let n = name_empty.len();
    if name_valid.len() != n
        || name_forbidden.len() != n
        || value_empty.len() != n
        || first_same_name.len() != n
    {
        return vec![-1];
    }
    let mut out = Vec::with_capacity(n);
    let mut group_slot: Vec<Option<i32>> = vec![None; n];
    let mut next_slot = 0i32;
    for i in 0..n {
        let first = first_same_name[i];
        if first < 0 || first as usize > i || first_same_name[first as usize] != first {
            return vec![-1];
        }
        let Some(keep) = entry_keep(
            name_empty[i],
            name_valid[i],
            name_forbidden[i],
            value_empty[i],
        ) else {
            return vec![-1];
        };
        if !keep {
            out.push(0);
            continue;
        }
        let slot = match group_slot[first as usize] {
            Some(slot) => slot,
            None => {
                let slot = next_slot;
                next_slot += 1;
                group_slot[first as usize] = Some(slot);
                slot
            }
        };
        out.push(slot + 1);
    }
    out
}

/// Per-line parse plan: 0 skip (blank/comment), 1..=5 issue
/// (kind = code-1, Dart enum order format/missingName/
/// invalidName/reserved/emptyValue), >=6 keep with
/// slot = code-6 (same duplicate-slot rule as normalize).
/// `first_same_name` is -1 for skip, no-colon and missing-name
/// lines, otherwise the first named line with the same trimmed
/// name.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_headers_block_plan(
    skip: Vec<bool>,
    has_colon: Vec<bool>,
    name_empty: Vec<bool>,
    name_valid: Vec<bool>,
    name_forbidden: Vec<bool>,
    value_empty: Vec<bool>,
    first_same_name: Vec<i32>,
) -> Vec<i32> {
    let n = skip.len();
    if has_colon.len() != n
        || name_empty.len() != n
        || name_valid.len() != n
        || name_forbidden.len() != n
        || value_empty.len() != n
        || first_same_name.len() != n
    {
        return vec![-1];
    }
    let mut out = Vec::with_capacity(n);
    let mut group_slot: Vec<Option<i32>> = vec![None; n];
    let mut next_slot = 0i32;
    for i in 0..n {
        let first = first_same_name[i];
        let named = !skip[i] && has_colon[i] && !name_empty[i];
        if named {
            if first < 0 || first as usize > i || first_same_name[first as usize] != first {
                return vec![-1];
            }
            let f = first as usize;
            if skip[f] || !has_colon[f] || name_empty[f] {
                return vec![-1];
            }
        } else if first != -1 {
            return vec![-1];
        }
        let code = match (
            skip[i],
            has_colon[i],
            name_empty[i],
            name_valid[i],
            name_forbidden[i],
            value_empty[i],
        ) {
            (true, false, false, false, false, false) => 0,
            (false, false, false, false, false, false) => 1,
            (false, true, true, false, false, false) => 2,
            (false, true, false, false, false, false) => 3,
            (false, true, false, true, true, false) => 4,
            (false, true, false, true, false, true) => 5,
            (false, true, false, true, false, false) => {
                let slot = match group_slot[first as usize] {
                    Some(slot) => slot,
                    None => {
                        let slot = next_slot;
                        next_slot += 1;
                        group_slot[first as usize] = Some(slot);
                        slot
                    }
                };
                6 + slot
            }
            _ => return vec![-1],
        };
        out.push(code);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_plan_slots_and_decline() {
        // keep A, drop forbidden, keep B, duplicate A overwrites
        // slot 0, group C drops first (empty) then keeps at slot 2.
        let plan = normalize_headers_plan(
            vec![false, false, false, false, false, false],
            vec![true, true, true, true, true, true],
            vec![false, true, false, false, false, false],
            vec![false, false, false, false, true, false],
            vec![0, 1, 2, 0, 4, 4],
        );
        assert_eq!(plan, vec![1, 0, 2, 1, 0, 3]);
        assert_eq!(
            normalize_headers_plan(vec![], vec![], vec![], vec![], vec![]),
            Vec::<i32>::new()
        );
        // Ragged, impossible flags, bad first index.
        assert_eq!(
            normalize_headers_plan(vec![true], vec![], vec![], vec![], vec![0]),
            vec![-1]
        );
        assert_eq!(
            normalize_headers_plan(
                vec![true],
                vec![true],
                vec![false],
                vec![false],
                vec![0]
            ),
            vec![-1]
        );
        assert_eq!(
            normalize_headers_plan(
                vec![false],
                vec![true],
                vec![false],
                vec![false],
                vec![1]
            ),
            vec![-1]
        );
    }

    #[test]
    fn parse_plan_codes_slots_and_decline() {
        // skip, keep A, format, missing, invalid, reserved,
        // empty, duplicate A overwrites slot 0, keep B slot 1.
        let plan = parse_headers_block_plan(
            vec![true, false, false, false, false, false, false, false, false],
            vec![false, true, false, true, true, true, true, true, true],
            vec![false, false, false, true, false, false, false, false, false],
            vec![false, true, false, false, false, true, true, true, true],
            vec![false, false, false, false, false, true, false, false, false],
            vec![false, false, false, false, false, false, true, false, false],
            vec![-1, 1, -1, -1, 4, 5, 6, 1, 8],
        );
        assert_eq!(plan, vec![0, 6, 1, 2, 3, 4, 5, 6, 7]);
        assert_eq!(
            parse_headers_block_plan(
                vec![true],
                vec![false],
                vec![false],
                vec![false],
                vec![false],
                vec![false],
                vec![-1]
            ),
            vec![0]
        );
        // Flag set on a skip line, first index on a skip line.
        assert_eq!(
            parse_headers_block_plan(
                vec![true],
                vec![true],
                vec![false],
                vec![false],
                vec![false],
                vec![false],
                vec![-1]
            ),
            vec![-1]
        );
        assert_eq!(
            parse_headers_block_plan(
                vec![true],
                vec![false],
                vec![false],
                vec![false],
                vec![false],
                vec![false],
                vec![0]
            ),
            vec![-1]
        );
    }
}
