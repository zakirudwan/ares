//! Stateful decision plans for `bot_display_rfb.dart`.
//! Flag/code/count only: framebuffer/clipboard bytes, desktop name and
//! refusal text never cross; Dart decodes protocol counts, computes
//! contains flags, and executes every send/phase side effect. The
//! take-or-wait guard of each phase stays in Dart before its plan.
//! A plan of -1 (impossible count/flag) declines to the Dart original.

const MAX_DIMENSION: i64 = 8192;
const MAX_FRAMEBUFFER_BYTES: i64 = 96 * 1024 * 1024;
const MAX_SKIP: i64 = 1024 * 1024;
const MAX_TEXT: i64 = 4096;
const UINT32_MAX: i64 = 0xFFFF_FFFF;

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}


plan!(
    /// Byte-queue take: 0 return null (wait), 1 take count bytes
    /// (take(0) succeeds with an empty list). Negative counts
    /// decline.
    rfb_queue_take(count: i64, length: i64) {
        if count < 0 || length < 0 { return -1; }
        i64::from(count <= length)
    }
);
plan!(
    /// Version verdict: 0 refuse, else the chosen minor 3/7/8
    /// (minor >= 8 -> 8, == 7 -> 7, else 3). major_eq3 is guarded
    /// by match_found; minor is sent as 0 unless major_eq3, and is
    /// a 3-digit regex group, so outside 0..=999 declines.
    rfb_version(match_found: bool, major_eq3: bool, minor: i64) {
        if major_eq3 && !match_found { return -1; }
        if !(0..=999).contains(&minor) { return -1; }
        if minor != 0 && !major_eq3 { return -1; }
        if !major_eq3 { 0 } else if minor >= 8 { 8 } else if minor == 7 { 7 } else { 3 }
    }
);
plan!(
    /// Mode 0 (v3 security type): 0 failureLength, 1 clientInit,
    /// 2 refuse. Mode 1 (security result): 0 clientInit,
    /// 1 failureLength. Other modes and non-uint32 values decline.
    rfb_security_u32(mode: i64, value: i64) {
        if !(0..=1).contains(&mode) { return -1; }
        if !(0..=UINT32_MAX).contains(&value) { return -1; }
        if mode == 0 {
            if value == 0 { 0 } else if value == 1 { 1 } else { 2 }
        } else {
            i64::from(value != 0)
        }
    }
);
plan!(
    /// Security type count: 0 failureLength, 1 wait for the type
    /// list. Dart stores the count before this plan, as the
    /// original does. Outside 0..=255 declines.
    rfb_security_count(count: i64) {
        if !(0..=255).contains(&count) { return -1; }
        i64::from(count != 0)
    }
);
plan!(
    /// Security types: 0 refuse (no None type), 1 send [1] then
    /// securityResult (minor >= 8), 2 send [1] then clientInit.
    /// Minor 3 keeps code 2 as the original else branch would,
    /// though that phase is unreachable for minor 3. A minor
    /// outside {3, 7, 8} declines.
    rfb_security_types(contains_none: bool, minor: i64) {
        if minor != 3 && minor != 7 && minor != 8 { return -1; }
        if !contains_none { 0 } else if minor >= 8 { 1 } else { 2 }
    }
);
plan!(
    /// Pending text/name length: 0 refuse, 1 continue (<= 4096).
    /// Dart stores _pending before this plan, as the original
    /// does. Non-uint32 values decline.
    rfb_text_limit(pending: i64) {
        if !(0..=UINT32_MAX).contains(&pending) { return -1; }
        i64::from(pending <= MAX_TEXT)
    }
);
plan!(
    /// Resize: 0 refuse, 1 same size (framebuffer kept),
    /// 2 allocate a new framebuffer. Valid is 1..=8192 per side
    /// and width*height*4 <= 96 MiB (checked). Width/height are
    /// uint16 in the original, current size at most 8192 (0 before
    /// serverInit); counts outside those ranges decline.
    rfb_resize(width: i64, height: i64, cur_w: i64, cur_h: i64) {
        if !(0..=65535).contains(&width) || !(0..=65535).contains(&height) { return -1; }
        if !(0..=MAX_DIMENSION).contains(&cur_w) || !(0..=MAX_DIMENSION).contains(&cur_h) {
            return -1;
        }
        let bytes = width.checked_mul(height).and_then(|p| p.checked_mul(4));
        let valid = width >= 1 && height >= 1
            && width <= MAX_DIMENSION && height <= MAX_DIMENSION
            && matches!(bytes, Some(b) if b <= MAX_FRAMEBUFFER_BYTES);
        if !valid { 0 } else if width == cur_w && height == cur_h { 1 } else { 2 }
    }
);
plan!(
    /// Server message: 0 updateHeader, 1 colourMapHeader, 2 bell
    /// (stay in message), 3 cutTextHeader, 4 refuse. Outside
    /// 0..=255 declines.
    rfb_message(msg_type: i64) {
        if !(0..=255).contains(&msg_type) { return -1; }
        if msg_type <= 3 { msg_type } else { 4 }
    }
);
plan!(
    /// Update header: 0 finishUpdate (no rects), 1 rectHeader.
    /// Dart stores _rectsLeft before this plan. Outside
    /// 0..=65535 declines.
    rfb_update_header(rects: i64) {
        if !(0..=65535).contains(&rects) { return -1; }
        i64::from(rects != 0)
    }
);
plan!(
    /// Rect encoding: 0 raw empty -> rectDone, 1 rectRaw,
    /// 2 rectCopy, 3 DesktopSize resize + rectDone, 4 refuse.
    /// pending (rectW*rectH*4) is sent only for raw encoding and
    /// stored in Dart before the zero check, after checkRect;
    /// a nonzero pending for another encoding declines.
    rfb_rect(encoding: i64, pending: i64) {
        if pending < 0 { return -1; }
        if pending != 0 && encoding != 0 { return -1; }
        match encoding {
            0 => i64::from(pending != 0),
            1 => 2,
            -223 => 3,
            _ => 4,
        }
    }
);
plan!(
    /// Rect bounds: 0 refuse, 1 ok (x+rect_w <= width and
    /// y+rect_h <= height, checked). Coordinates are uint16 in
    /// the original and the frame size at most 8192; counts
    /// outside those ranges decline.
    rfb_check_rect(x: i64, y: i64, rect_w: i64, rect_h: i64, width: i64, height: i64) {
        if !(0..=65535).contains(&x) || !(0..=65535).contains(&y)
            || !(0..=65535).contains(&rect_w) || !(0..=65535).contains(&rect_h)
        {
            return -1;
        }
        if !(0..=MAX_DIMENSION).contains(&width) || !(0..=MAX_DIMENSION).contains(&height) {
            return -1;
        }
        let ok = matches!(x.checked_add(rect_w), Some(v) if v <= width)
            && matches!(y.checked_add(rect_h), Some(v) if v <= height);
        i64::from(ok)
    }
);
plan!(
    /// Skip length: 0 refuse oversized, 1 enter skip phase
    /// (<= 1 MiB). Dart stores _pending/phase after a code 1, as
    /// the original sets them after the check. Negative declines.
    rfb_skip(count: i64) {
        if count < 0 { return -1; }
        i64::from(count <= MAX_SKIP)
    }
);
plan!(
    /// Rect done (rects_left already decremented in Dart):
    /// 0 finishUpdate, 1 rectHeader. A negative count declines.
    rfb_rect_done(rects_left: i64) {
        if rects_left < 0 { return -1; }
        i64::from(rects_left > 0)
    }
);
plan!(
    /// Teardown mask: 1 run teardown, 2 completeError on ready,
    /// 4 onClosed (mode 0 shutdown only; mode 1 close never sets
    /// it). ready_completed is guarded by !closed. The per-mode
    /// ordering of cancel/close/ready stays in Dart. Other modes
    /// decline.
    rfb_teardown(mode: i64, closed: bool, ready_completed: bool) {
        if !(0..=1).contains(&mode) { return -1; }
        if ready_completed && closed { return -1; }
        if closed {
            0
        } else {
            1 | i64::from(!ready_completed) << 1 | i64::from(mode == 0) << 2
        }
    }
);
plan!(
    /// Pointer clamp: returns clamp(value, 0, extent - 1) as a
    /// count (the Dart wrapper max is extent - 1). An extent
    /// below 1 declines; the isLive gate stays in Dart.
    rfb_clamp(value: i64, extent: i64) {
        if extent < 1 { return -1; }
        value.clamp(0, extent - 1)
    }
);
plan!(
    /// Keysym choice: 0 return, 1 tab, 2 backspace, 3 escape,
    /// 4 rune as-is (< 0x100), 5 0x01000000 | rune. The rune
    /// value itself stays in Dart. At most one special flag may
    /// be set; rune_lt_100 is guarded by no special flag.
    rfb_keysym(is_return: bool, is_tab: bool, is_backspace: bool, is_escape: bool, rune_lt_100: bool) {
        let specials = i64::from(is_return) + i64::from(is_tab)
            + i64::from(is_backspace) + i64::from(is_escape);
        if specials > 1 { return -1; }
        if rune_lt_100 && specials > 0 { return -1; }
        if is_return { 0 } else if is_tab { 1 } else if is_backspace { 2 }
        else if is_escape { 3 } else if rune_lt_100 { 4 } else { 5 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn queue_version_security() {
        assert_eq!(rfb_queue_take(0, 0), 1);
        assert_eq!(rfb_queue_take(5, 4), 0);
        assert_eq!(rfb_queue_take(-1, 4), -1);
        assert_eq!(rfb_version(true, true, 8), 8);
        assert_eq!(rfb_version(true, true, 889), 8);
        assert_eq!(rfb_version(true, true, 7), 7);
        assert_eq!(rfb_version(true, true, 3), 3);
        assert_eq!(rfb_version(true, true, 0), 3);
        assert_eq!(rfb_version(false, false, 0), 0);
        assert_eq!(rfb_version(true, false, 8), -1);
        assert_eq!(rfb_version(true, true, 1000), -1);
        assert_eq!(rfb_security_u32(0, 0), 0);
        assert_eq!(rfb_security_u32(0, 1), 1);
        assert_eq!(rfb_security_u32(0, 2), 2);
        assert_eq!(rfb_security_u32(1, 0), 0);
        assert_eq!(rfb_security_u32(1, 1), 1);
        assert_eq!(rfb_security_u32(2, 0), -1);
        assert_eq!(rfb_security_u32(0, UINT32_MAX + 1), -1);
        assert_eq!(rfb_security_count(0), 0);
        assert_eq!(rfb_security_count(3), 1);
        assert_eq!(rfb_security_count(256), -1);
        assert_eq!(rfb_security_types(true, 8), 1);
        assert_eq!(rfb_security_types(true, 7), 2);
        assert_eq!(rfb_security_types(true, 3), 2);
        assert_eq!(rfb_security_types(false, 8), 0);
        assert_eq!(rfb_security_types(true, 5), -1);
    }

    #[test]
    fn text_resize_message_update() {
        assert_eq!(rfb_text_limit(4096), 1);
        assert_eq!(rfb_text_limit(4097), 0);
        assert_eq!(rfb_text_limit(-1), -1);
        assert_eq!(rfb_resize(800, 600, 0, 0), 2);
        assert_eq!(rfb_resize(800, 600, 800, 600), 1);
        assert_eq!(rfb_resize(0, 600, 0, 0), 0);
        assert_eq!(rfb_resize(8193, 10, 0, 0), 0);
        assert_eq!(rfb_resize(8192, 8192, 0, 0), 0);
        assert_eq!(rfb_resize(65536, 10, 0, 0), -1);
        assert_eq!(rfb_resize(10, 10, 8193, 0), -1);
        assert_eq!(rfb_message(0), 0);
        assert_eq!(rfb_message(2), 2);
        assert_eq!(rfb_message(3), 3);
        assert_eq!(rfb_message(4), 4);
        assert_eq!(rfb_message(256), -1);
        assert_eq!(rfb_update_header(0), 0);
        assert_eq!(rfb_update_header(2), 1);
        assert_eq!(rfb_update_header(65536), -1);
    }

    #[test]
    fn rect_check_skip_done() {
        assert_eq!(rfb_rect(0, 0), 0);
        assert_eq!(rfb_rect(0, 16), 1);
        assert_eq!(rfb_rect(1, 0), 2);
        assert_eq!(rfb_rect(-223, 0), 3);
        assert_eq!(rfb_rect(5, 0), 4);
        assert_eq!(rfb_rect(1, 16), -1);
        assert_eq!(rfb_check_rect(0, 0, 800, 600, 800, 600), 1);
        assert_eq!(rfb_check_rect(1, 0, 800, 600, 800, 600), 0);
        assert_eq!(rfb_check_rect(0, 0, 0, 0, 0, 0), 1);
        assert_eq!(rfb_check_rect(-1, 0, 1, 1, 10, 10), -1);
        assert_eq!(rfb_check_rect(0, 0, 1, 1, 8193, 10), -1);
        assert_eq!(rfb_skip(MAX_SKIP), 1);
        assert_eq!(rfb_skip(MAX_SKIP + 1), 0);
        assert_eq!(rfb_skip(-1), -1);
        assert_eq!(rfb_rect_done(0), 0);
        assert_eq!(rfb_rect_done(2), 1);
        assert_eq!(rfb_rect_done(-1), -1);
    }

    #[test]
    fn teardown_clamp_keysym() {
        assert_eq!(rfb_teardown(0, false, false), 7);
        assert_eq!(rfb_teardown(0, false, true), 5);
        assert_eq!(rfb_teardown(1, false, false), 3);
        assert_eq!(rfb_teardown(1, false, true), 1);
        assert_eq!(rfb_teardown(0, true, false), 0);
        assert_eq!(rfb_teardown(0, true, true), -1);
        assert_eq!(rfb_clamp(5, 10), 5);
        assert_eq!(rfb_clamp(-3, 10), 0);
        assert_eq!(rfb_clamp(99, 10), 9);
        assert_eq!(rfb_clamp(5, 0), -1);
        assert_eq!(rfb_keysym(true, false, false, false, false), 0);
        assert_eq!(rfb_keysym(false, true, false, false, false), 1);
        assert_eq!(rfb_keysym(false, false, false, false, true), 4);
        assert_eq!(rfb_keysym(false, false, false, false, false), 5);
        assert_eq!(rfb_keysym(true, true, false, false, false), -1);
        assert_eq!(rfb_keysym(true, false, false, false, true), -1);
    }
}
