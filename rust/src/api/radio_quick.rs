//! Presentation radio and desktop quick-entry decisions. Dart keeps the
//! player, channels, preferences, processes, widgets and originals as
//! fallback. No credential or secret value crosses into Rust.

const STATION_IDS: [&str; 7] = [
    "chillsynth",
    "nightride",
    "darksynth",
    "spacesynth",
    "paradise-main",
    "paradise-mellow",
    "eve-radio",
];
const STATION_SEARCH: [&str; 7] = [
    "chillsynth nightride fm",
    "nightride nightride fm",
    "darksynth nightride fm",
    "spacesynth nightride fm",
    "main mix radio paradise",
    "mellow mix radio paradise",
    "eve radio gamingnow",
];

fn edge_non_ascii(s: &str) -> bool {
    s.chars().next().is_some_and(|c| !c.is_ascii())
        || s.chars().next_back().is_some_and(|c| !c.is_ascii())
}

fn trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

/// Station index for a stored id, or -1 when unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_station_index(id: String) -> i32 {
    STATION_IDS
        .iter()
        .position(|known| *known == id)
        .map_or(-1, |index| index as i32)
}

/// Every station broadcaster in list order, deduplicated.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_broadcasters() -> String {
    "Nightride FM, Radio Paradise, GamingNow".to_string()
}

/// 1 when the station exposes an Icecast metadata endpoint.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_metadata_code(station: i32) -> i32 {
    i32::from(station >= 0 && station != 4 && station != 5)
}

/// Stored volume: a finite number clamped to 0..=1, otherwise 0.25.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_stored_volume(is_num: bool, value: f64) -> f64 {
    if is_num && value.is_finite() {
        value.clamp(0.0, 1.0)
    } else {
        0.25
    }
}

/// Volume to apply, or NaN to decline to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_clamp_volume(value: f64) -> f64 {
    if value.is_finite() {
        value.clamp(0.0, 1.0)
    } else {
        f64::NAN
    }
}

/// Search result indices: pins first in pin order, then the catalogue,
/// deduplicated, filtered by the trimmed lowercase query. [-1] declines a
/// non-ASCII query so Dart Unicode trim/lowercase stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_search_indices(query: String, pins: Vec<i32>) -> Vec<i32> {
    if !query.is_ascii() {
        return vec![-1];
    }
    let text = trim_ascii(&query).to_ascii_lowercase();
    let mut order: Vec<i32> = Vec::new();
    for index in pins.into_iter().chain(0..7) {
        if (0..7).contains(&index) && !order.contains(&index) {
            order.push(index);
        }
    }
    order
        .into_iter()
        .filter(|index| STATION_SEARCH[*index as usize].contains(&text))
        .collect()
}

/// Next station index in the pins-first queue.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_next_index(current: i32, pins: Vec<i32>) -> i32 {
    let queue = radio_search_indices(String::new(), pins);
    let position = queue.iter().position(|index| *index == current);
    match position {
        Some(at) => queue[(at + 1) % queue.len()],
        None => -1,
    }
}

/// 1 while connecting or playing (status indices 1 and 2).
#[flutter_rust_bridge::frb(sync)]
pub fn radio_active_code(status: i32) -> i32 {
    i32::from(status == 1 || status == 2)
}

/// 1 when play may open a stream from silence.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_play_code(closed: bool, enabled: bool, active: bool) -> i32 {
    i32::from(!closed && enabled && !active)
}

/// Select plan: 0 ignore, 1 reconnect, 2 stay paused and notify.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_select_code(closed: bool, same: bool, was_active: bool) -> i32 {
    if closed || same {
        0
    } else if was_active {
        1
    } else {
        2
    }
}

/// Enabled plan: 0 ignore, 1 pause, 2 notify.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_enabled_code(closed: bool, same: bool, value: bool) -> i32 {
    if closed || same {
        0
    } else if value {
        2
    } else {
        1
    }
}

/// 1 when a lifecycle change must pause the stream.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_lifecycle_code(paused: bool, hidden: bool, detached: bool) -> i32 {
    i32::from(paused || hidden || detached)
}

/// Metadata feed plan: 0 close and clear, 1 keep the running feed,
/// 2 create a feed.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_feed_code(
    closed: bool,
    open_sheets: i32,
    status: i32,
    has_endpoint: bool,
    has_feed: bool,
) -> i32 {
    if closed || open_sheets == 0 || status != 2 || !has_endpoint {
        0
    } else if has_feed {
        1
    } else {
        2
    }
}

/// 1 when a metadata response may be read (200 within the byte limit).
#[flutter_rust_bridge::frb(sync)]
pub fn radio_fetch_code(status: i32, content_length: f64) -> i32 {
    i32::from(status == 200 && content_length <= 256.0 * 1024.0)
}

/// 1 when a metadata chunk must abort the read.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_chunk_code(closed: bool, current: f64, chunk: f64) -> i32 {
    i32::from(closed || current + chunk > 256.0 * 1024.0)
}

/// Credit plan for one Icecast source: ["1", credit], ["0"] no credit,
/// ["-1"] decline so Dart Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn radio_credit_plan(title: String, artist: String, meta_artist: String) -> Vec<String> {
    if edge_non_ascii(&title) || edge_non_ascii(&artist) || edge_non_ascii(&meta_artist) {
        return vec!["-1".to_string()];
    }
    let title = trim_ascii(&title);
    if title.is_empty() {
        return vec!["0".to_string()];
    }
    let artist = trim_ascii(&artist);
    let artist = if artist.is_empty() {
        trim_ascii(&meta_artist)
    } else {
        artist
    };
    // Dart: ^(.+?)\s+[-–—]\s+(.+)$ with the first separator that matches.
    let bytes: Vec<char> = title.chars().collect();
    for at in 1..bytes.len() {
        if !matches!(bytes[at], '-' | '\u{2013}' | '\u{2014}') {
            continue;
        }
        if !bytes[at - 1].is_whitespace() {
            continue;
        }
        let mut end = at + 1;
        if end >= bytes.len() || !bytes[end].is_whitespace() {
            continue;
        }
        while end < bytes.len() && bytes[end].is_whitespace() {
            end += 1;
        }
        if end >= bytes.len() {
            continue;
        }
        let head: String = bytes[..at].iter().collect();
        let head = trim_ascii(&head);
        let tail: String = bytes[end..].iter().collect();
        let tail = trim_ascii(&tail);
        if head.is_empty() || tail.is_empty() {
            continue;
        }
        if artist.is_empty() || head == artist {
            return vec!["1".to_string(), format!("{head} \u{2014} {tail}")];
        }
        break;
    }
    if artist.is_empty() {
        vec!["1".to_string(), title.to_string()]
    } else {
        vec!["1".to_string(), format!("{artist} \u{2014} {title}")]
    }
}

/// 1 when a quick-entry chat id matches ^[A-Za-z0-9._-]{1,128}$.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_valid_id(id: String) -> i32 {
    i32::from(
        !id.is_empty()
            && id.len() <= 128
            && id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-')),
    )
}

/// Drop control runes except tab and newline, exactly like Dart _clean.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_clean(text: String) -> String {
    text.chars()
        .filter(|c| *c == '\n' || *c == '\t' || (*c >= ' ' && *c != '\u{7f}'))
        .collect()
}

/// Appearance indices [themeMode, accent, textSize], or [-1] invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_appearance_plan(mode: String, accent: String, text_size: String) -> Vec<i32> {
    let modes = ["system", "light", "dark"];
    let accents = ["blue", "violet", "green", "orange", "pink", "teal"];
    let sizes = ["system", "small", "default", "large", "extra_large"];
    let find = |list: &[&str], value: &str| {
        list.iter()
            .position(|known| *known == value)
            .map(|index| index as i32)
    };
    match (
        find(&modes, &mode),
        find(&accents, &accent),
        find(&sizes, &text_size),
    ) {
        (Some(mode), Some(accent), Some(size)) => vec![mode, accent, size],
        _ => vec![-1],
    }
}

/// 1 when a locale matches ^[a-zA-Z]{2,3}([_-][a-zA-Z]{2,4})?$.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_locale_code(locale: String) -> i32 {
    let (head, tail) = match locale.split_once(['_', '-']) {
        Some((head, tail)) => (head, Some(tail)),
        None => (locale.as_str(), None),
    };
    let alpha = |part: &str, min: usize, max: usize| {
        part.len() >= min && part.len() <= max && part.bytes().all(|b| b.is_ascii_alphabetic())
    };
    i32::from(alpha(head, 2, 3) && tail.is_none_or(|part| alpha(part, 2, 4)))
}

/// Bounded title plan: ["1", title] cleaned, whitespace-collapsed and
/// shortened to 59 runes plus an ellipsis, or ["-1"] decline so Dart
/// Unicode whitespace handling stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_title_plan(title: String) -> Vec<String> {
    if title.chars().any(|c| !c.is_ascii() && c.is_whitespace()) {
        return vec!["-1".to_string()];
    }
    let cleaned = quick_clean(title);
    let mut collapsed = String::new();
    let mut pending_space = false;
    for c in cleaned.chars() {
        if matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r') {
            pending_space = !collapsed.is_empty();
        } else {
            if pending_space {
                collapsed.push(' ');
                pending_space = false;
            }
            collapsed.push(c);
        }
    }
    if collapsed.chars().count() > 60 {
        let kept: String = collapsed.chars().take(59).collect();
        vec!["1".to_string(), format!("{kept}\u{2026}")]
    } else {
        vec!["1".to_string(), collapsed]
    }
}

/// Indices of chats kept by the bounded launch frame before the frame-size
/// check: valid ids only, first occurrence wins, at most twelve.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_bounded_indices(ids: Vec<String>) -> Vec<i32> {
    let mut kept: Vec<i32> = Vec::new();
    let mut seen: Vec<&str> = Vec::new();
    for (index, id) in ids.iter().enumerate() {
        if kept.len() >= 12 {
            break;
        }
        if quick_valid_id(id.clone()) == 0 || seen.contains(&id.as_str()) {
            continue;
        }
        seen.push(id.as_str());
        kept.push(index as i32);
    }
    kept
}

/// Prefill text plan: ["1", text] cleaned and trimmed within the UTF-16
/// bound, ["0"] rejected, ["-1"] decline so Dart Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_prefill_plan(raw: String) -> Vec<String> {
    let cleaned = quick_clean(raw);
    if edge_non_ascii(&cleaned) {
        return vec!["-1".to_string()];
    }
    let text = trim_ascii(&cleaned);
    if text.is_empty() || text.encode_utf16().count() > 4000 {
        return vec!["0".to_string()];
    }
    vec!["1".to_string(), text.to_string()]
}

/// Session plan: 0 new chat, 1 offered chat, 2 rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_session_code(has_session: bool, is_string: bool, offered: bool) -> i32 {
    if !has_session {
        0
    } else if is_string && offered {
        1
    } else {
        2
    }
}

/// Toggle plan: 0 close the open window, 1 show.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_toggle_code(has_process: bool, starting: bool) -> i32 {
    i32::from(!(has_process && !starting))
}

/// Show plan: 0 disposed, 1 already open, 2 start or join the start.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_show_code(disposed: bool, has_process: bool, starting: bool) -> i32 {
    if disposed {
        0
    } else if has_process && !starting {
        1
    } else {
        2
    }
}

/// Ready-line plan: 0 ignore, 1 ready, 2 failed.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_ready_code(line: String) -> i32 {
    match line.as_str() {
        "ARES_QUICK_ENTRY_READY_V1" => 1,
        "ARES_QUICK_ENTRY_FAILED_V1" => 2,
        _ => 0,
    }
}

/// 1 when a hand-back line may be parsed.
#[flutter_rust_bridge::frb(sync)]
pub fn quick_handback_code(handed_back: bool, same_process: bool) -> i32 {
    i32::from(!handed_back && same_process)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn radio_decisions() {
        assert_eq!(radio_station_index("paradise-main".into()), 4);
        assert_eq!(radio_station_index("nope".into()), -1);
        assert_eq!(radio_metadata_code(4), 0);
        assert_eq!(radio_metadata_code(0), 1);
        assert_eq!(radio_stored_volume(true, 2.0), 1.0);
        assert_eq!(radio_stored_volume(false, 0.5), 0.25);
        assert_eq!(radio_stored_volume(true, f64::NAN), 0.25);
        assert!(radio_clamp_volume(f64::INFINITY).is_nan());
        assert_eq!(radio_search_indices("night".into(), vec![6]), vec![0, 1, 2, 3]);
        assert_eq!(radio_search_indices("é".into(), vec![]), vec![-1]);
        assert_eq!(radio_next_index(6, vec![6]), 0);
        assert_eq!(radio_next_index(3, vec![]), 4);
        assert_eq!(radio_feed_code(false, 1, 2, true, false), 2);
        assert_eq!(radio_feed_code(false, 0, 2, true, false), 0);
        assert_eq!(
            radio_credit_plan("A - B".into(), "".into(), "".into()),
            vec!["1", "A \u{2014} B"]
        );
        assert_eq!(
            radio_credit_plan("Song".into(), "Artist".into(), "".into()),
            vec!["1", "Artist \u{2014} Song"]
        );
        assert_eq!(
            radio_credit_plan("  ".into(), "Artist".into(), "".into()),
            vec!["0"]
        );
    }

    #[test]
    fn quick_decisions() {
        assert_eq!(quick_valid_id("chat_1.2-3".into()), 1);
        assert_eq!(quick_valid_id("bad id".into()), 0);
        assert_eq!(quick_clean("a\u{1}b\tc\nd\u{7f}".into()), "ab\tc\nd");
        assert_eq!(
            quick_appearance_plan("dark".into(), "pink".into(), "large".into()),
            vec![2, 4, 3]
        );
        assert_eq!(
            quick_appearance_plan("dark".into(), "red".into(), "large".into()),
            vec![-1]
        );
        assert_eq!(quick_locale_code("id_ID".into()), 1);
        assert_eq!(quick_locale_code("english".into()), 0);
        assert_eq!(
            quick_title_plan("  a \n b  ".into()),
            vec!["1", "a b"]
        );
        assert_eq!(
            quick_bounded_indices(vec!["a".into(), "a".into(), "bad id".into(), "b".into()]),
            vec![0, 3]
        );
        assert_eq!(quick_prefill_plan(" hi ".into()), vec!["1", "hi"]);
        assert_eq!(quick_prefill_plan("   ".into()), vec!["0"]);
        assert_eq!(quick_ready_code("ARES_QUICK_ENTRY_READY_V1".into()), 1);
        assert_eq!(quick_show_code(false, true, false), 1);
    }
}
