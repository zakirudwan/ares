//! Provider embed detection, ported from `detectEmbed` in
//! `lib/core/presentation/inline_embeds.dart`.
//!
//! Pure URL classification: which provider a link names and the detail
//! (video id, track, place, coordinates). Network previews, consent and
//! widgets stay Dart. Returns a JSON object `{provider, id, detail}`,
//! the string `"null"` for no embed, or `""` when the URL shape is one
//! this port does not claim to parse identically to Dart's `Uri`
//! (invalid percent escapes), so the caller falls back to Dart.

use fancy_regex::Regex;
use serde_json::json;
use std::sync::OnceLock;

const MAX_URL_LENGTH: usize = 2048;

const PINTEREST_DOMAINS: &[&str] = &[
    "pinterest.com",
    "pinterest.co.uk",
    "pinterest.com.au",
    "pinterest.ca",
    "pinterest.de",
    "pinterest.fr",
    "pinterest.es",
    "pinterest.it",
    "pinterest.pt",
    "pinterest.ie",
    "pinterest.nz",
    "pinterest.jp",
    "pinterest.co.kr",
    "pinterest.com.mx",
    "pinterest.at",
    "pinterest.ch",
    "pinterest.se",
    "pinterest.dk",
    "pinterest.ph",
    "pinterest.cl",
];

const GOOGLE_DOMAINS: &[&str] = &[
    "google.com",
    "google.co.uk",
    "google.com.au",
    "google.ca",
    "google.de",
    "google.fr",
    "google.es",
    "google.it",
    "google.nl",
    "google.be",
    "google.ch",
    "google.at",
    "google.ie",
    "google.co.nz",
    "google.co.jp",
    "google.co.kr",
    "google.co.in",
    "google.com.br",
    "google.com.mx",
    "google.com.sg",
    "google.com.hk",
    "google.com.tw",
    "google.co.za",
    "google.se",
    "google.no",
    "google.dk",
    "google.fi",
    "google.pl",
    "google.pt",
];

fn host_is(host: &str, domain: &str) -> bool {
    host == domain
        || host
            .strip_suffix(domain)
            .is_some_and(|prefix| prefix.ends_with('.'))
}

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// Percent-decode like Dart's `Uri.decodeComponent`. `None` on an
/// invalid escape or non-UTF-8 result: the caller falls back to Dart.
fn percent_decode(raw: &str, plus_as_space: bool) -> Option<String> {
    let bytes = raw.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                let hex = raw.get(i + 1..i + 3)?;
                if !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
                    return None;
                }
                out.push(u8::from_str_radix(hex, 16).ok()?);
                i += 3;
            }
            b'+' if plus_as_space => {
                out.push(b' ');
                i += 1;
            }
            byte => {
                out.push(byte);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn is_youtube_id(text: &str) -> bool {
    text.len() == 11
        && text
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn is_digits(text: &str) -> bool {
    !text.is_empty() && text.len() <= 32 && text.bytes().all(|b| b.is_ascii_digit())
}

fn is_slug(text: &str) -> bool {
    !text.is_empty()
        && text.len() <= 64
        && text
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn is_spotify_id(text: &str) -> bool {
    !text.is_empty() && text.len() <= 64 && text.bytes().all(|b| b.is_ascii_alphanumeric())
}

fn lat_lng_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"@(-?\d{1,3}(?:\.\d{1,12})?),(-?\d{1,3}(?:\.\d{1,12})?)(?:,(\d{1,2}(?:\.\d{1,6})?)z)?")
            .expect("static regex")
    })
}

fn osm_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"map=(\d{1,2}(?:\.\d{1,6})?)/(-?\d{1,3}(?:\.\d{1,12})?)/(-?\d{1,3}(?:\.\d{1,12})?)")
            .expect("static regex")
    })
}

struct ParsedUrl {
    host: String,
    path: String,
    segments: Vec<String>,
    query: Vec<(String, String)>,
    fragment: String,
}

impl ParsedUrl {
    fn query_param(&self, name: &str) -> Option<&str> {
        // Dart's queryParameters map keeps the last value.
        self.query
            .iter()
            .rev()
            .find(|(key, _)| key == name)
            .map(|(_, value)| value.as_str())
    }
}

/// Mirror of `_webUri` plus the pieces `detectEmbed` reads. `Err(())`
/// means "not a web URI" (Dart returns null); `Ok(None)` means the
/// shape is not claimed identical, so Dart decides.
fn parse_web_uri(raw: &str) -> Result<Option<ParsedUrl>, ()> {
    if raw.is_empty() || utf16_len(raw) > MAX_URL_LENGTH {
        return Err(());
    }
    let trimmed = raw.trim();
    let Some(scheme_end) = trimmed.find("://") else {
        return Err(());
    };
    let scheme = trimmed[..scheme_end].to_lowercase();
    if scheme != "https" && scheme != "http" {
        return Err(());
    }
    let rest = &trimmed[scheme_end + 3..];
    let authority_end = rest
        .find(['/', '?', '#'])
        .unwrap_or(rest.len());
    let authority = &rest[..authority_end];
    let tail = &rest[authority_end..];
    // userInfo must be empty.
    let host_port = match authority.rfind('@') {
        Some(at) => {
            if at > 0 {
                return Err(());
            }
            &authority[at + 1..]
        }
        None => authority,
    };
    let host = if let Some(close) = host_port.strip_prefix('[').and_then(|s| s.find(']')) {
        &host_port[..close + 2]
    } else {
        match host_port.rfind(':') {
            Some(colon) => {
                let port = &host_port[colon + 1..];
                if port.is_empty() || !port.bytes().all(|b| b.is_ascii_digit()) {
                    return Ok(None);
                }
                &host_port[..colon]
            }
            None => host_port,
        }
    };
    if host.is_empty()
        || host
            .chars()
            .any(|c| c.is_whitespace() || c.is_control())
    {
        return Err(());
    }
    // Dart percent-encodes a non-ASCII host into punycode-free escaped
    // form that matches no provider; either way it is never a match,
    // but let Dart decide to be exact.
    if !host.is_ascii() || host.contains('%') {
        return Ok(None);
    }

    let (before_fragment, fragment_raw) = match tail.find('#') {
        Some(hash) => (&tail[..hash], &tail[hash + 1..]),
        None => (tail, ""),
    };
    let (path, query_raw) = match before_fragment.find('?') {
        Some(mark) => (&before_fragment[..mark], &before_fragment[mark + 1..]),
        None => (before_fragment, ""),
    };
    let Some(fragment) = percent_decode(fragment_raw, false) else {
        return Ok(None);
    };
    let mut segments = Vec::new();
    for segment in path.split('/') {
        if segment.is_empty() {
            continue;
        }
        let Some(decoded) = percent_decode(segment, false) else {
            return Ok(None);
        };
        segments.push(decoded);
    }
    let mut query = Vec::new();
    if !query_raw.is_empty() {
        for pair in query_raw.split('&') {
            if pair.is_empty() {
                continue;
            }
            let (key, value) = match pair.find('=') {
                Some(eq) => (&pair[..eq], &pair[eq + 1..]),
                None => (pair, ""),
            };
            let (Some(key), Some(value)) = (
                percent_decode(key, true),
                percent_decode(value, true),
            ) else {
                return Ok(None);
            };
            query.push((key, value));
        }
    }
    Ok(Some(ParsedUrl {
        host: host.to_lowercase(),
        path: path.to_string(),
        segments,
        query,
        fragment,
    }))
}

fn make(provider: &str, detail: &str) -> String {
    json!({
        "provider": provider,
        "id": format!("{provider}:{detail}"),
        "detail": detail,
    })
    .to_string()
}

/// Detect a provider embed in `raw`. See module docs for the return
/// contract (`""` = Dart fallback, `"null"` = no embed).
#[flutter_rust_bridge::frb(sync)]
pub fn detect_embed(raw: String) -> String {
    let parsed = match parse_web_uri(&raw) {
        Err(()) => return "null".to_string(),
        Ok(None) => return String::new(),
        Ok(Some(parsed)) => parsed,
    };
    let mut host = parsed.host.as_str();
    if let Some(stripped) = host.strip_suffix('.') {
        host = stripped;
    }
    let segments = &parsed.segments;
    let first = segments.first().map(String::as_str);

    if host_is(host, "youtu.be")
        || host_is(host, "youtube.com")
        || host_is(host, "youtube-nocookie.com")
    {
        let id = if host_is(host, "youtu.be") {
            first.unwrap_or("")
        } else if first == Some("watch") {
            parsed.query_param("v").unwrap_or("")
        } else if segments.len() > 1
            && matches!(first, Some("embed" | "shorts" | "live" | "v"))
        {
            &segments[1]
        } else {
            ""
        };
        return if is_youtube_id(id) {
            make("youtube", id)
        } else {
            "null".to_string()
        };
    }
    if host_is(host, "vimeo.com") {
        return match segments.iter().rev().find(|s| is_digits(s)) {
            Some(id) => make("vimeo", id),
            None => "null".to_string(),
        };
    }
    if host_is(host, "instagram.com") {
        if segments.len() < 2 {
            return "null".to_string();
        }
        let kind = if segments[0] == "reels" {
            "reel"
        } else {
            &segments[0]
        };
        if !matches!(kind, "p" | "reel" | "tv") || !is_slug(&segments[1]) {
            return "null".to_string();
        }
        return make("instagram", &format!("{kind}/{}", segments[1]));
    }
    if PINTEREST_DOMAINS.iter().any(|d| host_is(host, d)) {
        if segments.len() < 2 || segments[0] != "pin" || !is_digits(&segments[1]) {
            return "null".to_string();
        }
        return make("pinterest", &segments[1]);
    }
    if host_is(host, "tiktok.com") {
        let id = segments
            .iter()
            .position(|s| s == "video")
            .and_then(|at| segments.get(at + 1))
            .map(String::as_str)
            .unwrap_or("");
        return if is_digits(id) {
            make("tiktok", id)
        } else {
            "null".to_string()
        };
    }
    if host_is(host, "twitter.com") || host_is(host, "x.com") {
        let id = segments
            .iter()
            .position(|s| s == "status")
            .and_then(|at| segments.get(at + 1))
            .map(String::as_str)
            .unwrap_or("");
        return if is_digits(id) {
            make("twitter", id)
        } else {
            "null".to_string()
        };
    }
    if host == "open.spotify.com" {
        let start = usize::from(first.is_some_and(|s| s.starts_with("intl-")));
        if segments.len() < start + 2 {
            return "null".to_string();
        }
        let kind = &segments[start];
        let id = &segments[start + 1];
        if !matches!(
            kind.as_str(),
            "album" | "artist" | "episode" | "playlist" | "show" | "track"
        ) || !is_spotify_id(id)
        {
            return "null".to_string();
        }
        return make("spotify", &format!("{kind}/{id}"));
    }
    if GOOGLE_DOMAINS.iter().any(|d| host_is(host, d)) {
        if !host.starts_with("maps.") && !parsed.path.starts_with("/maps") {
            return "null".to_string();
        }
        let path = if utf16_len(&parsed.path) > 1024 {
            ""
        } else {
            &parsed.path
        };
        let coords = lat_lng_regex()
            .captures(path)
            .ok()
            .flatten()
            .map(|caps| {
                format!(
                    "{},{}",
                    caps.get(1).map_or("", |m| m.as_str()),
                    caps.get(2).map_or("", |m| m.as_str())
                )
            });
        let query = parsed
            .query_param("q")
            .or_else(|| parsed.query_param("query"));
        let place = segments
            .iter()
            .position(|s| s == "place")
            .and_then(|at| segments.get(at + 1))
            .map(|s| s.split('@').next().unwrap_or("").replace('+', " "))
            .unwrap_or_default();
        let detail = match coords {
            Some(coords) => coords,
            None => match query {
                Some(query) if !query.trim().is_empty() => query.trim().to_string(),
                _ => place.trim().to_string(),
            },
        };
        if detail.is_empty() || utf16_len(&detail) > 200 {
            return "null".to_string();
        }
        return make("googlemaps", &detail);
    }
    if host_is(host, "openstreetmap.org") {
        if utf16_len(&parsed.fragment) > 256 {
            return "null".to_string();
        }
        return match osm_regex().captures(&parsed.fragment).ok().flatten() {
            Some(caps) => make(
                "openstreetmap",
                &format!(
                    "{},{}",
                    caps.get(2).map_or("", |m| m.as_str()),
                    caps.get(3).map_or("", |m| m.as_str())
                ),
            ),
            None => "null".to_string(),
        };
    }
    "null".to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn id_of(raw: &str) -> Option<String> {
        let out = detect_embed(raw.to_string());
        if out == "null" {
            return None;
        }
        let value: serde_json::Value = serde_json::from_str(&out).expect("json");
        Some(value["id"].as_str().expect("id").to_string())
    }

    #[test]
    fn recognises_every_provider() {
        // Golden cases from test/inline_embeds_test.dart.
        let cases = [
            ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "youtube:dQw4w9WgXcQ"),
            ("https://youtu.be/dQw4w9WgXcQ?t=42", "youtube:dQw4w9WgXcQ"),
            ("https://m.youtube.com/shorts/dQw4w9WgXcQ", "youtube:dQw4w9WgXcQ"),
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ", "youtube:dQw4w9WgXcQ"),
            ("https://vimeo.com/channels/staff/76979871", "vimeo:76979871"),
            ("https://player.vimeo.com/video/76979871", "vimeo:76979871"),
            ("https://www.instagram.com/reels/Cabc_12/", "instagram:reel/Cabc_12"),
            ("https://www.pinterest.co.uk/pin/123456/", "pinterest:123456"),
            ("https://www.tiktok.com/@someone/video/7234567890", "tiktok:7234567890"),
            ("https://x.com/someone/status/1790000000000000000", "twitter:1790000000000000000"),
            ("https://mobile.twitter.com/a/status/42", "twitter:42"),
            (
                "https://open.spotify.com/intl-de/track/4uLU6hMCjMI75M1A2tKUQC",
                "spotify:track/4uLU6hMCjMI75M1A2tKUQC",
            ),
            (
                "https://maps.google.com/maps?q=Sydney+Opera+House",
                "googlemaps:Sydney Opera House",
            ),
            (
                "https://www.google.com.au/maps/place/Bondi+Beach/@-33.89,151.27,15z",
                "googlemaps:-33.89,151.27",
            ),
            (
                "https://www.openstreetmap.org/#map=15/-33.8568/151.2153",
                "openstreetmap:-33.8568,151.2153",
            ),
        ];
        for (url, expected) in cases {
            assert_eq!(id_of(url).as_deref(), Some(expected), "{url}");
        }
    }

    #[test]
    fn hostile_hosts_never_match() {
        for url in [
            "https://eviltiktok.com/@a/video/123",
            "https://tiktok.com.evil.example/@a/video/123",
            "https://maps.google.evil.example/maps?q=Sydney",
            "https://google.evil.example/maps?q=Sydney",
            "https://notgoogle.com/maps?q=Sydney",
            "https://evilpinterest.com/pin/123",
            "https://pinterest.evil.example/pin/123",
            "https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ",
            "https://notyoutube.com/watch?v=dQw4w9WgXcQ",
            "https://evilx.com/a/status/1",
            "https://x.com.evil.example/a/status/1",
            "https://open.spotify.com.evil.example/track/abc",
            "https://evil.open.spotify.com.example/track/abc",
            "https://user:pw@www.youtube.com/watch?v=dQw4w9WgXcQ",
            "ftp://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "javascript:alert(1)",
            "https://www.google.com/search?q=maps",
            "https://www.youtube.com/watch?v=short",
        ] {
            assert_eq!(id_of(url), None, "{url}");
        }
    }

    #[test]
    fn unclaimed_shapes_fall_back() {
        assert_eq!(detect_embed("https://youtu.be/%zz".to_string()), "");
        assert_eq!(detect_embed("".to_string()), "null");
    }
}
