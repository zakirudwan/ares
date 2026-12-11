//! Pure decisions from `core/widgets/resume_session_picker.dart`.
//! Only flags/codes/counts cross; query/id/title/error/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn rsp_sheet_scroll_controlled_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_init_search_route(list_available: bool) -> i64 {
    if list_available { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_body_route(list_available: bool) -> i64 {
    if list_available { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_search_start_loading_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_search_clears_error_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_search_success_route(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_search_error_route(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_loading_indicator_route(loading: bool) -> i64 {
    if loading { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_error_route(has_error: bool) -> i64 {
    if has_error { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_empty_route(loading: bool, has_error: bool, row_count: i64) -> i64 {
    if !loading && !has_error && row_count == 0 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_title_route(title_empty: bool) -> i64 {
    if title_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn rsp_padding_code() -> i64 { 16 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn resume_session_picker_match_dart() {
        assert_eq!(rsp_sheet_scroll_controlled_code(), 1);
        assert_eq!(rsp_init_search_route(true), 1);
        assert_eq!(rsp_init_search_route(false), 0);
        assert_eq!(rsp_body_route(true), 1);
        assert_eq!(rsp_body_route(false), 0);
        assert_eq!(rsp_search_start_loading_code(), 1);
        assert_eq!(rsp_search_clears_error_code(), 1);
        assert_eq!(rsp_search_success_route(true), 1);
        assert_eq!(rsp_search_success_route(false), 0);
        assert_eq!(rsp_search_error_route(true), 1);
        assert_eq!(rsp_search_error_route(false), 0);
        assert_eq!(rsp_loading_indicator_route(true), 1);
        assert_eq!(rsp_loading_indicator_route(false), 0);
        assert_eq!(rsp_error_route(true), 1);
        assert_eq!(rsp_error_route(false), 0);
        assert_eq!(rsp_empty_route(false, false, 0), 1);
        assert_eq!(rsp_empty_route(true, false, 0), 0);
        assert_eq!(rsp_empty_route(false, true, 0), 0);
        assert_eq!(rsp_empty_route(false, false, 2), 0);
        assert_eq!(rsp_title_route(true), 1);
        assert_eq!(rsp_title_route(false), 0);
        assert_eq!(rsp_padding_code(), 16);
    }
}
