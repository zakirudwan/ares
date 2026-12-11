//! Pure decisions from `nextgen/ui/certificate_picker.dart`.
//! Only flags/codes/counts cross; label, file name, path, password,
//! certificate bytes and PEM markers stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_size_gate_code(size: i64, max_bytes: i64) -> i64 {
    // 0 = too large, 1 = allowed. Strictly greater: exactly max is allowed.
    if size > max_bytes {
        0
    } else {
        1
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_pick_break_code(has_config: bool, is_waiting: bool) -> i64 {
    // 1 = break the pick loop, 0 = try the next file. A fresh error or
    // password prompt does not stop the loop; only a complete identity does.
    if has_config && !is_waiting {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_retry_gate_code(
    has_pending_bytes: bool,
    has_pending_name: bool,
    password_is_empty: bool,
    busy: bool,
) -> i64 {
    // 1 = retry runs, 0 = return silently. Password emptiness is computed
    // in Dart without trim: a spaces-only password is allowed through.
    if has_pending_bytes && has_pending_name && !password_is_empty && !busy {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_import_null_code(has_cert_marker: bool, has_key_marker: bool) -> i64 {
    // 1 = stage certificate, wait for key; 2 = stage key, wait for
    // certificate; 0 = not a certificate. Certificate wins when both
    // markers are present (Dart short-circuits the key check).
    if has_cert_marker {
        1
    } else if has_key_marker {
        2
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_replace_code(has_next: bool, has_previous: bool, previous_is_initial: bool) -> i64 {
    // Bitmask: 1 = retain next, 2 = release and discard previous.
    // The initial identity is never released here.
    let mut code = 0;
    if has_next {
        code |= 1;
    }
    if has_previous && !previous_is_initial {
        code |= 2;
    }
    code
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_dispose_discard_code(
    committed: bool,
    has_config: bool,
    config_is_initial: bool,
) -> i64 {
    // 1 = discard on dispose, 0 = keep. `committed` is a permanent latch:
    // an identity staged after a commit is not discarded either.
    if !committed && has_config && !config_is_initial {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn ngcp_pick_label_code(busy: bool, has_config: bool) -> i64 {
    // 2 = importing, 1 = pick a different certificate, 0 = pick.
    // Busy wins over having a config.
    if busy {
        2
    } else if has_config {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn certificate_picker_match_dart() {
        for (size, want) in [(0, 1), (1048575, 1), (1048576, 1), (1048577, 0)] {
            assert_eq!(ngcp_size_gate_code(size, 1048576), want);
        }
        for has_config in [false, true] {
            for is_waiting in [false, true] {
                let want = if has_config && !is_waiting { 1 } else { 0 };
                assert_eq!(ngcp_pick_break_code(has_config, is_waiting), want);
            }
        }
        for bits in 0..16 {
            let (pb, pn, empty, busy) =
                (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0, bits & 8 != 0);
            let want = if pb && pn && !empty && !busy { 1 } else { 0 };
            assert_eq!(ngcp_retry_gate_code(pb, pn, empty, busy), want);
        }
        for has_cert in [false, true] {
            for has_key in [false, true] {
                let want = if has_cert {
                    1
                } else if has_key {
                    2
                } else {
                    0
                };
                assert_eq!(ngcp_import_null_code(has_cert, has_key), want);
            }
        }
        for bits in 0..8 {
            let (next, prev, initial) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0);
            let mut want = 0;
            if next {
                want |= 1;
            }
            if prev && !initial {
                want |= 2;
            }
            assert_eq!(ngcp_replace_code(next, prev, initial), want);
        }
        for bits in 0..8 {
            let (committed, has, initial) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0);
            let want = if !committed && has && !initial { 1 } else { 0 };
            assert_eq!(ngcp_dispose_discard_code(committed, has, initial), want);
        }
        for busy in [false, true] {
            for has_config in [false, true] {
                let want = if busy {
                    2
                } else if has_config {
                    1
                } else {
                    0
                };
                assert_eq!(ngcp_pick_label_code(busy, has_config), want);
            }
        }
    }
}
