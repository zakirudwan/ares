//! Pure decisions from `nextgen/ui/phone_use_remote_guide.dart`.
//! Only flags/codes cross; asset path, URL and l10n text stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn purg_should_load_code(has_text_future: bool) -> i64 {
    // 1 = load now, 0 = a future already exists. An errored/pending/done
    // future still locks: no retry for the State's lifetime.
    if has_text_future {
        0
    } else {
        1
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn purg_show_browser_error_code(launch_ok: bool, mounted: bool) -> i64 {
    // 1 = show the error SnackBar, 0 = stay silent. `mounted` is read in
    // Dart after the await; launch exception and `false` are the same here.
    if !launch_ok && mounted {
        1
    } else {
        0
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn purg_body_state_code(has_error: bool, has_data: bool) -> i64 {
    // 2 = error, 0 = loading, 1 = data. Error beats data; connectionState
    // is ignored entirely, as in the original builder.
    if has_error {
        2
    } else if !has_data {
        0
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn phone_use_remote_guide_match_dart() {
        for has_text in [false, true] {
            let want = if has_text { 0 } else { 1 };
            assert_eq!(purg_should_load_code(has_text), want);
        }
        for ok in [false, true] {
            for mounted in [false, true] {
                let want = if !ok && mounted { 1 } else { 0 };
                assert_eq!(purg_show_browser_error_code(ok, mounted), want);
            }
        }
        // Full 4-combination table, including error+data -> error.
        for has_error in [false, true] {
            for has_data in [false, true] {
                let want = if has_error {
                    2
                } else if !has_data {
                    0
                } else {
                    1
                };
                assert_eq!(purg_body_state_code(has_error, has_data), want);
            }
        }
    }
}
