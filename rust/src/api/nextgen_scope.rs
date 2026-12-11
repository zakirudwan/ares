//! Pure decisions from `nextgen/ui/nextgen_scope.dart`.
//! Only flags/codes cross; gateway/connections equality stays Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngsc_update_should_notify_code(gateway_changed: bool, connections_changed: bool) -> i64 {
    // Only gateway/connections notify; connManager, callbacks, localRuntime
    // and every other field changing alone never notifies dependents.
    if gateway_changed || connections_changed {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn nextgen_scope_match_dart() {
        // Full 4-combination truth table. In Dart the gateway term
        // short-circuits, so connections equality is not evaluated when the
        // gateway changed; that combination is still 1 here.
        for gateway in [false, true] {
            for connections in [false, true] {
                let want = if gateway || connections { 1 } else { 0 };
                assert_eq!(ngsc_update_should_notify_code(gateway, connections), want);
            }
        }
    }
}
