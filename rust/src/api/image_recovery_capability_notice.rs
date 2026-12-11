//! Pure decisions from `core/widgets/image_recovery_capability_notice.dart`.
//! Only flags/codes/counts cross; text/l10n/key stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ircn_initial_expanded_code() -> i64 { 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_toggle_expanded_code(expanded: bool) -> i64 {
    if expanded { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_text_route(is_rest_sse: bool) -> i64 {
    if is_rest_sse { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_semantics_button_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_semantics_expanded_code(expanded: bool) -> i64 {
    if expanded { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_max_lines_code(expanded: bool) -> i64 {
    if expanded { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_overflow_route(expanded: bool) -> i64 {
    if expanded { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_trailing_icon_route(expanded: bool) -> i64 {
    if expanded { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_padding_horizontal_code() -> i64 { 8 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_padding_vertical_code() -> i64 { 4 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_icon_size_code() -> i64 { 16 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_leading_icon_right_code() -> i64 { 6 }
#[flutter_rust_bridge::frb(sync)]
pub fn ircn_leading_icon_top_code() -> i64 { 1 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn image_recovery_capability_notice_match_dart() {
        assert_eq!(ircn_initial_expanded_code(), 0);
        assert_eq!(ircn_toggle_expanded_code(true), 0);
        assert_eq!(ircn_toggle_expanded_code(false), 1);
        assert_eq!(ircn_text_route(true), 0);
        assert_eq!(ircn_text_route(false), 1);
        assert_eq!(ircn_semantics_button_code(), 1);
        assert_eq!(ircn_semantics_expanded_code(true), 1);
        assert_eq!(ircn_semantics_expanded_code(false), 0);
        assert_eq!(ircn_max_lines_code(true), 0);
        assert_eq!(ircn_max_lines_code(false), 1);
        assert_eq!(ircn_overflow_route(true), 0);
        assert_eq!(ircn_overflow_route(false), 1);
        assert_eq!(ircn_trailing_icon_route(true), 1);
        assert_eq!(ircn_trailing_icon_route(false), 0);
        assert_eq!(ircn_padding_horizontal_code(), 8);
        assert_eq!(ircn_padding_vertical_code(), 4);
        assert_eq!(ircn_icon_size_code(), 16);
        assert_eq!(ircn_leading_icon_right_code(), 6);
        assert_eq!(ircn_leading_icon_top_code(), 1);
    }
}
