//! Pure decisions from `core/widgets/attachment_preview_dialog.dart`. Only
//! flags, codes and counts cross; bytes, filename, path, extension, text and
//! callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn apd_text_truncated(len: i64, max_bytes: i64) -> bool {
    len > max_bytes
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_text_prefix_len(len: i64, max_bytes: i64) -> i64 {
    if len > max_bytes {
        max_bytes
    } else {
        len
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_text_reject(has_nul: bool, controls: i64, prefix_len: i64) -> bool {
    has_nul || controls > prefix_len / 10
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_feedback_code(
    too_large: bool,
    over_phone_limit: bool,
    download_failed: bool,
    saved: bool,
    save_cancelled: bool,
    save_failed: bool,
    share_failed: bool,
) -> i64 {
    // 0..6 in enum order, 7 none.
    if too_large {
        0
    } else if over_phone_limit {
        1
    } else if download_failed {
        2
    } else if saved {
        3
    } else if save_cancelled {
        4
    } else if save_failed {
        5
    } else if share_failed {
        6
    } else {
        7
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_actions_enabled(active: bool, acting: bool) -> bool {
    active && !acting
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_actions_code(card: bool) -> i64 {
    // 0 wrap actions, 1 card row.
    if card {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_save_icon_code(acting: bool) -> i64 {
    // 0 download icon, 1 progress.
    if acting {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_route_code(active: bool) -> i64 {
    // 0 shrink, 1 dialog.
    if active {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_cinema(image: bool) -> bool {
    image
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_feedback_visible(has_feedback: bool) -> bool {
    has_feedback
}
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn apd_content_code(
    has_bytes: bool,
    loading: bool,
    image: bool,
    audio: bool,
    parked: bool,
    video: bool,
    video_supported: bool,
    document: bool,
    pdf: bool,
    pdf_supported: bool,
    text: bool,
) -> i64 {
    // 0 loading, 1 retry, 2 image, 3 audio, 4 video, 5 document,
    // 6 pdf unavailable, 7 pdf, 8 text, 9 no preview.
    // Order preserved: unsupported/parked video falls through.
    if !has_bytes {
        if loading {
            0
        } else {
            1
        }
    } else if image {
        2
    } else if audio {
        3
    } else if !parked && video && video_supported {
        4
    } else if document {
        5
    } else if pdf {
        if pdf_supported {
            7
        } else {
            6
        }
    } else if text {
        8
    } else {
        9
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_text_view_code(has_text: bool, markdown: bool) -> i64 {
    // 0 unavailable, 1 markdown, 2 plain selectable.
    if !has_text {
        0
    } else if markdown {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_truncated_visible(truncated: bool) -> bool {
    truncated
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_image_bound(thumbnail: bool) -> i64 {
    if thumbnail {
        1080
    } else {
        2048
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_stale(mounted: bool, generation_same: bool) -> bool {
    !mounted || !generation_same
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_render_refused(has_document: bool, rendering: bool) -> bool {
    !has_document || rendering
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_render_stale(mounted: bool, generation_same: bool, same_document: bool) -> bool {
    !mounted || !generation_same || !same_document
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_clear_rendering(mounted: bool, generation_same: bool) -> bool {
    mounted && generation_same
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_close_on_dispose(has_document: bool) -> bool {
    has_document
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_body_code(loading: bool, failed: bool) -> i64 {
    // 0 loading, 1 failed, 2 page. Loading wins, as in the original ternary.
    if loading {
        0
    } else if failed {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_nav_visible(has_document: bool) -> bool {
    has_document
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_prev_enabled(loading: bool, page: i64) -> bool {
    !loading && page > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_next_enabled(loading: bool, page: i64, page_count: i64) -> bool {
    !loading && page + 1 < page_count
}
#[flutter_rust_bridge::frb(sync)]
pub fn apd_pdf_page_label(page: i64) -> i64 {
    page + 1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn attachment_preview_dialog_decisions() {
        assert!(apd_text_truncated(65537, 65536));
        assert!(!apd_text_truncated(65536, 65536));
        assert_eq!(apd_text_prefix_len(10, 65536), 10);
        assert_eq!(apd_text_prefix_len(70000, 65536), 65536);
        assert!(apd_text_reject(true, 0, 10));
        assert!(apd_text_reject(false, 2, 10));
        assert!(!apd_text_reject(false, 1, 10));
        assert_eq!(
            apd_feedback_code(true, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            apd_feedback_code(false, false, false, false, false, false, true),
            6
        );
        assert_eq!(
            apd_feedback_code(false, false, false, false, false, false, false),
            7
        );
        assert!(apd_actions_enabled(true, false));
        assert!(!apd_actions_enabled(true, true));
        assert!(!apd_actions_enabled(false, false));
        assert_eq!(apd_actions_code(true), 1);
        assert_eq!(apd_actions_code(false), 0);
        assert_eq!(apd_save_icon_code(true), 1);
        assert_eq!(apd_route_code(false), 0);
        assert!(apd_cinema(true) && !apd_cinema(false));
        assert!(apd_feedback_visible(true));
        // content order + fallthrough
        let c = |hb, l, i, a, p, v, vs, d, pdf, ps, t| {
            apd_content_code(hb, l, i, a, p, v, vs, d, pdf, ps, t)
        };
        assert_eq!(
            c(false, true, true, false, false, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            c(false, false, false, false, false, false, false, false, false, false, false),
            1
        );
        assert_eq!(
            c(true, false, true, true, false, true, true, true, true, true, true),
            2
        );
        assert_eq!(
            c(true, false, false, true, false, true, true, false, false, false, false),
            3
        );
        assert_eq!(
            c(true, false, false, false, false, true, true, false, false, false, false),
            4
        );
        // parked video falls through to document/text/info
        assert_eq!(
            c(true, false, false, false, true, true, true, true, false, false, false),
            5
        );
        assert_eq!(
            c(true, false, false, false, false, true, false, false, false, false, true),
            8
        );
        assert_eq!(
            c(true, false, false, false, false, false, false, false, true, false, true),
            6
        );
        assert_eq!(
            c(true, false, false, false, false, false, false, false, true, true, false),
            7
        );
        assert_eq!(
            c(true, false, false, false, false, false, false, false, false, false, false),
            9
        );
        assert_eq!(apd_text_view_code(false, true), 0);
        assert_eq!(apd_text_view_code(true, true), 1);
        assert_eq!(apd_text_view_code(true, false), 2);
        assert!(apd_truncated_visible(true));
        assert_eq!(apd_image_bound(true), 1080);
        assert_eq!(apd_image_bound(false), 2048);
        assert!(apd_pdf_stale(false, true));
        assert!(apd_pdf_stale(true, false));
        assert!(!apd_pdf_stale(true, true));
        assert!(apd_pdf_render_refused(false, false));
        assert!(apd_pdf_render_refused(true, true));
        assert!(!apd_pdf_render_refused(true, false));
        assert!(apd_pdf_render_stale(true, true, false));
        assert!(apd_pdf_clear_rendering(true, true));
        assert!(!apd_pdf_clear_rendering(false, true));
        assert!(apd_pdf_close_on_dispose(true));
        assert_eq!(apd_pdf_body_code(true, true), 0);
        assert_eq!(apd_pdf_body_code(false, true), 1);
        assert_eq!(apd_pdf_body_code(false, false), 2);
        assert!(apd_pdf_nav_visible(true));
        assert!(apd_pdf_prev_enabled(false, 1));
        assert!(!apd_pdf_prev_enabled(false, 0));
        assert!(!apd_pdf_prev_enabled(true, 1));
        assert!(apd_pdf_next_enabled(false, 0, 2));
        assert!(!apd_pdf_next_enabled(false, 1, 2));
        assert_eq!(apd_pdf_page_label(0), 1);
    }
}
