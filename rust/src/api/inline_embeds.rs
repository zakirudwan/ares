//! Decision plans for `inline_embeds.dart`.
//! Flag/code/count only: URLs, hosts, ids, titles and bodies never cross;
//! Dart computes equality/regex/contains flags with guarded short-circuit
//! and executes every side effect. A plan of -1 (impossible flag
//! combination) is a fail-loud plan error in Dart (throws); it does not
//! decline to the Dart original, which is itself plan-gated.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// 0 null uri, 1 uri. Child flags only when parsing was attempted and
    /// produced a uri; decline otherwise impossible combinations.
    iem_web_uri_gate(len: i64, parsed_null: bool, scheme_ok: bool, host_empty: bool, userinfo_nonempty: bool) {
        if len < 0 { return -1; }
        let attempted = (1..=2048).contains(&len);
        if parsed_null && !attempted { return -1; }
        if (scheme_ok || host_empty || userinfo_nonempty) && (!attempted || parsed_null) {
            return -1;
        }
        i64::from(attempted && !parsed_null && scheme_ok && !host_empty && !userinfo_nonempty)
    }
);
plan!(
    /// 0 return null, 1 build descriptor, 2 fall through to Dart detect.
    iem_detect_reply_route(reply_null_word: bool, reply_empty: bool, decoded_is_map: bool, provider_known: bool, uri_ok: bool) {
        if reply_empty && reply_null_word { return -1; }
        if decoded_is_map && (reply_null_word || reply_empty) { return -1; }
        if provider_known && !decoded_is_map { return -1; }
        if uri_ok && !provider_known { return -1; }
        if reply_null_word { 0 } else if provider_known && uri_ok { 1 } else { 2 }
    }
);
plan!(
    /// 0 segments.firstOrNull, 1 query v, 2 segments[1].
    iem_youtube_id_source(is_youtu_be: bool, first_watch: bool, seg_len: i64, first_in_embed_set: bool) {
        if seg_len < 0 { return -1; }
        if first_watch && is_youtu_be { return -1; }
        if first_in_embed_set && (is_youtu_be || first_watch || seg_len <= 1) { return -1; }
        if is_youtu_be { 0 } else if first_watch { 1 } else if first_in_embed_set { 2 } else { 0 }
    }
);
plan!(
    /// 0 null, 1 make. Instagram type/slug gate.
    iem_instagram_gate(seg_len: i64, type_known: bool, slug_ok: bool) {
        if seg_len < 0 { return -1; }
        if type_known && seg_len < 2 { return -1; }
        if slug_ok && !type_known { return -1; }
        i64::from(type_known && slug_ok)
    }
);
plan!(
    /// 0 null, 1 make. Pinterest pin/digits gate.
    iem_pin_gate(seg_len: i64, first_pin: bool, digits_ok: bool) {
        if seg_len < 0 { return -1; }
        if first_pin && seg_len < 2 { return -1; }
        if digits_ok && !first_pin { return -1; }
        i64::from(first_pin && digits_ok)
    }
);
plan!(
    /// 0 null, 1 make. Indexed id (tiktok video / twitter status).
    iem_indexed_id_gate(at: i64, seg_len: i64, digits_ok: bool) {
        if at < -1 || seg_len < 0 || at >= seg_len { return -1; }
        let id_present = at >= 0 && at + 1 < seg_len;
        if digits_ok && !id_present { return -1; }
        i64::from(id_present && digits_ok)
    }
);
plan!(
    /// 0 null, 1 make. Spotify type/id gate at start 0 or 1.
    iem_spotify_gate(start: i64, seg_len: i64, type_known: bool, id_ok: bool) {
        if !(0..=1).contains(&start) || seg_len < 0 { return -1; }
        if type_known && seg_len < start + 2 { return -1; }
        if id_ok && !type_known { return -1; }
        i64::from(type_known && id_ok)
    }
);
plan!(
    /// 0 coords detail, 1 query detail, 2 place detail, 3 null.
    iem_google_detail(coords_found: bool, query_nonempty: bool, place_nonempty: bool, detail_len: i64) {
        if detail_len < 0 { return -1; }
        if query_nonempty && coords_found { return -1; }
        if place_nonempty && (coords_found || query_nonempty) { return -1; }
        let source = coords_found || query_nonempty || place_nonempty;
        if detail_len > 0 && !source { return -1; }
        if source && detail_len == 0 { return -1; }
        if detail_len == 0 || detail_len > 200 { 3 }
        else if coords_found { 0 } else if query_nonempty { 1 } else { 2 }
    }
);
plan!(
    /// 0 null, 1 make. OSM fragment match gate.
    iem_osm_gate(fragment_len: i64, match_found: bool) {
        if fragment_len < 0 { return -1; }
        if match_found && fragment_len > 256 { return -1; }
        i64::from(match_found)
    }
);
plan!(
    /// 0 return [], 1 cached take, 2 parse, 3 cache empty then take.
    iem_bare_scan_gate(markdown_len: i64, cached_found: bool, hints_found: bool) {
        if markdown_len < 0 { return -1; }
        let in_range = (1..=65536).contains(&markdown_len);
        if (cached_found || hints_found) && !in_range { return -1; }
        if hints_found && cached_found { return -1; }
        if !in_range { 0 } else if cached_found { 1 } else if hints_found { 2 } else { 3 }
    }
);
plan!(
    /// 0 ignore/stop, 1 anchor done no embed, 2 anchor with embed,
    /// 3 code/pre return, 4 recurse children.
    iem_bare_visit(found_len: i64, is_element: bool, tag_a: bool, href_nonnull: bool, text_matches: bool, embed_found: bool, tag_code_pre: bool) {
        if found_len < 0 { return -1; }
        let active = found_len < 8 && is_element;
        if (tag_a || href_nonnull || text_matches || embed_found || tag_code_pre) && !active {
            return -1;
        }
        if href_nonnull && !tag_a { return -1; }
        if text_matches && !href_nonnull { return -1; }
        if embed_found && !text_matches { return -1; }
        if tag_code_pre && tag_a { return -1; }
        if !active { 0 }
        else if tag_a { if embed_found { 2 } else { 1 } }
        else if tag_code_pre { 3 } else { 4 }
    }
);
plan!(
    /// 0 throw not allowed, 1 make request.
    iem_fetch_target_gate(scheme_https: bool, host_empty: bool, userinfo_nonempty: bool, allowed_ok: bool) {
        if allowed_ok && (!scheme_https || host_empty || userinfo_nonempty) { return -1; }
        i64::from(scheme_https && !host_empty && !userinfo_nonempty && allowed_ok)
    }
);
plan!(
    /// 0 redirect, 1 redirect refused, 2 request failed, 3 too large,
    /// 4 read body capped.
    iem_fetch_status(status: i64, has_location: bool, hop: i64, content_length: i64, max_bytes: i64) {
        if status < 0 || hop < 0 || content_length < -1 { return -1; }
        let redirect = (300..400).contains(&status);
        if has_location && !redirect { return -1; }
        if content_length != -1 && status != 200 { return -1; }
        if redirect {
            if has_location && hop < 3 { 0 } else { 1 }
        } else if status != 200 { 2 }
        else if content_length > max_bytes { 3 } else { 4 }
    }
);
plan!(
    /// 0 dispose and throw too large, 1 instantiate codec.
    iem_image_dims(width: i64, height: i64) {
        if width < 0 || height < 0 { return -1; }
        let pixels = width.checked_mul(height);
        i64::from(width > 0 && height > 0 && matches!(pixels, Some(p) if p <= 40_000_000))
    }
);
plan!(
    /// 0 false, 1 true. Endpoint/thumbnail request allowance.
    iem_request_allowed(has_endpoint: bool, scheme_https: bool, host_eq_endpoint: bool, thumbnail_domain_match: bool) {
        if scheme_https && !has_endpoint { return -1; }
        if host_eq_endpoint && !(has_endpoint && scheme_https) { return -1; }
        if thumbnail_domain_match && !(has_endpoint && scheme_https && !host_eq_endpoint) {
            return -1;
        }
        i64::from(host_eq_endpoint || thumbnail_domain_match)
    }
);
plan!(
    /// 0 done value, 1 join in-flight, 2 fetch new and store.
    iem_preview_route(has_done: bool, has_inflight: bool) {
        if has_inflight && has_done { return -1; }
        if has_done { 0 } else if has_inflight { 1 } else { 2 }
    }
);
plan!(
    /// Mask: 1 title from post text, 2 YouTube thumbnail,
    /// 4 thumbnail from thumbnail_url.
    iem_fetch_preview(has_endpoint: bool, provider_twitter: bool, provider_youtube: bool, thumb_is_string: bool, thumb_uri_ok: bool, thumb_allowed: bool) {
        if provider_twitter && provider_youtube { return -1; }
        if (provider_twitter || provider_youtube || thumb_is_string) && !has_endpoint {
            return -1;
        }
        if thumb_is_string && provider_youtube { return -1; }
        if thumb_uri_ok && !thumb_is_string { return -1; }
        if thumb_allowed && !thumb_uri_ok { return -1; }
        i64::from(provider_twitter)
            | i64::from(provider_youtube) << 1
            | i64::from(thumb_allowed) << 2
    }
);
plan!(
    /// 0 link (off), 1 loaded, 2 placeholder, 3 placeholder + always allow.
    iem_gate_route(mode_code: i64, once: bool, saved_allowed: bool, has_reading: bool, service_key_ok: bool) {
        if !(0..=2).contains(&mode_code) { return -1; }
        if (once || saved_allowed) && mode_code != 0 { return -1; }
        if saved_allowed && once { return -1; }
        let placeholder = mode_code == 0 && !once && !saved_allowed;
        if service_key_ok && !(placeholder && has_reading) { return -1; }
        if mode_code == 2 { 0 }
        else if mode_code == 1 || once || saved_allowed { 1 }
        else if service_key_ok { 3 } else { 2 }
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn web_uri_and_reply() {
        assert_eq!(iem_web_uri_gate(0, false, false, false, false), 0);
        assert_eq!(iem_web_uri_gate(2048, false, true, false, false), 1);
        assert_eq!(iem_web_uri_gate(2049, false, false, false, false), 0);
        assert_eq!(iem_web_uri_gate(5, true, true, false, false), -1);
        assert_eq!(iem_detect_reply_route(true, false, false, false, false), 0);
        assert_eq!(iem_detect_reply_route(false, false, true, true, true), 1);
        assert_eq!(iem_detect_reply_route(false, true, false, false, false), 2);
        assert_eq!(iem_detect_reply_route(false, false, false, true, false), -1);
    }

    #[test]
    fn provider_gates() {
        assert_eq!(iem_youtube_id_source(true, false, 1, false), 0);
        assert_eq!(iem_youtube_id_source(false, true, 1, false), 1);
        assert_eq!(iem_youtube_id_source(false, false, 2, true), 2);
        assert_eq!(iem_youtube_id_source(false, false, 1, true), -1);
        assert_eq!(iem_instagram_gate(2, true, true), 1);
        assert_eq!(iem_pin_gate(2, true, false), 0);
        assert_eq!(iem_indexed_id_gate(0, 2, true), 1);
        assert_eq!(iem_indexed_id_gate(2, 2, false), -1);
        assert_eq!(iem_spotify_gate(1, 3, true, true), 1);
        assert_eq!(iem_google_detail(false, false, true, 200), 2);
        assert_eq!(iem_google_detail(true, false, false, 201), 3);
        assert_eq!(iem_google_detail(false, false, false, 5), -1);
        assert_eq!(iem_osm_gate(257, true), -1);
    }

    #[test]
    fn bare_fetch_preview_gate() {
        assert_eq!(iem_bare_scan_gate(65537, false, false), 0);
        assert_eq!(iem_bare_scan_gate(10, false, false), 3);
        assert_eq!(iem_bare_visit(7, true, true, true, true, true, false), 2);
        assert_eq!(iem_bare_visit(8, true, true, false, false, false, false), -1);
        assert_eq!(iem_fetch_status(302, true, 2, -1, 10), 0);
        assert_eq!(iem_fetch_status(302, true, 3, -1, 10), 1);
        assert_eq!(iem_fetch_status(200, false, 0, 11, 10), 3);
        assert_eq!(iem_fetch_status(200, false, 0, -1, -2), 3);
        assert_eq!(iem_image_dims(8000, 5000), 1);
        assert_eq!(iem_image_dims(8001, 5000), 0);
        assert_eq!(iem_request_allowed(true, true, false, true), 1);
        assert_eq!(iem_preview_route(false, true), 1);
        assert_eq!(iem_fetch_preview(true, true, false, true, true, true), 5);
        assert_eq!(iem_gate_route(0, false, false, true, true), 3);
        assert_eq!(iem_gate_route(2, false, false, false, false), 0);
        assert_eq!(iem_gate_route(1, true, false, false, false), -1);
    }
}
