//! Shadow compare-only check for `CanonicalSessionRevisions`
//! (`canonical_rewind.dart`). Stateless: Dart stays the authority,
//! owns the session-id map, anonymous slots, epoch and poison, and
//! only asks Rust whether its own note outcome matches the mode
//! rules. Session ids, owners and hashes never cross; a mismatch
//! only poisons the Dart harness, never corrects Dart.

const LIMIT: i64 = 9_007_199_254_740_992;
const CAP: i64 = 512;

/// Compare one Dart note outcome against the mode rules.
/// Returns 1 match, 0 mismatch, -1 decline (inexact value or
/// unknown mode; Dart poisons its shadow epoch).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn sr_compare(
    mode: i64,
    matches: bool,
    has_known: bool,
    known: i64,
    revision: i64,
    result_has: bool,
    result: i64,
) -> i64 {
    if !(0..=4).contains(&mode)
        || !(-LIMIT..=LIMIT).contains(&revision)
        || (has_known && !(-LIMIT..=LIMIT).contains(&known))
        || (result_has && !(-LIMIT..=LIMIT).contains(&result))
    {
        return -1;
    }
    let store = match mode {
        0 | 3 => true,
        1 if !matches => false,
        _ => !has_known || revision > known,
    };
    let (want_has, want) = if store {
        (true, revision)
    } else {
        (has_known, known)
    };
    i64::from(result_has == want_has && (!want_has || result == want))
}

/// Slot allocation verdict: 1 allocate, 0 cap reached (poison,
/// never evict), -1 invalid slot/count.
#[flutter_rust_bridge::frb(sync)]
pub fn sr_slot_code(slot: i64, allocated: i64) -> i64 {
    if slot < 0 || !(0..=CAP).contains(&allocated) {
        -1
    } else if allocated >= CAP {
        0
    } else if slot == allocated {
        1
    } else {
        -1
    }
}

/// Epoch verdict: 1 fresh epoch, 0 stale epoch, -1 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn sr_epoch_code(epoch: i64, last_epoch: i64) -> i64 {
    if epoch <= 0 || last_epoch < 0 {
        -1
    } else if epoch > last_epoch {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compare_modes() {
        // session.info stores unconditionally, even backwards.
        assert_eq!(sr_compare(0, true, true, 9, 3, true, 3), 1);
        assert_eq!(sr_compare(0, true, true, 9, 3, true, 9), 0);
        // session.updated mismatch ignored.
        assert_eq!(sr_compare(1, false, false, 0, 7, false, 0), 1);
        // Raise-only modes never move backwards.
        assert_eq!(sr_compare(2, true, true, 9, 3, true, 9), 1);
        assert_eq!(sr_compare(4, true, false, 0, 3, true, 3), 1);
        assert_eq!(sr_compare(3, true, true, 9, 2, true, 2), 1);
        // Decline inexact / unknown mode.
        assert_eq!(sr_compare(0, true, false, 0, LIMIT + 1, true, 1), -1);
        assert_eq!(sr_compare(9, true, false, 0, 1, true, 1), -1);
    }

    #[test]
    fn slot_and_epoch() {
        assert_eq!(sr_slot_code(0, 0), 1);
        assert_eq!(sr_slot_code(511, 511), 1);
        assert_eq!(sr_slot_code(512, 512), 0);
        assert_eq!(sr_slot_code(3, 1), -1);
        assert_eq!(sr_epoch_code(2, 1), 1);
        assert_eq!(sr_epoch_code(1, 1), 0);
        assert_eq!(sr_epoch_code(0, 0), -1);
    }
}
