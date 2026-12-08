//! Cron schedule parsing plans from `lib/core/utils/cron_schedule.dart`.
//!
//! Job records, zone-name lookup, and display strings stay Dart; Dart
//! keeps the original expressions as fallback when the native library
//! is unavailable or a plan declines. Non-ASCII input declines so Dart
//! keeps its Unicode trim/case semantics.

fn is_ascii_trim(byte: u8) -> bool {
    matches!(byte, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r')
}

fn trim_ascii(text: &str) -> &str {
    text.trim_matches(|c: char| c.is_ascii() && is_ascii_trim(c as u8))
}

struct CronParsed {
    fields: [i32; 6],
    offset_minutes: Option<i32>,
}

fn digits(bytes: &[u8], start: usize, count: usize) -> Option<i32> {
    let slice = bytes.get(start..start + count)?;
    if !slice.iter().all(|b| b.is_ascii_digit()) {
        return None;
    }
    slice
        .iter()
        .try_fold(0i32, |acc, b| Some(acc * 10 + i32::from(b - b'0')))
}

/// Manual equivalent of the Dart ISO pattern in cron_schedule.dart.
fn parse_iso(raw: &str) -> Option<CronParsed> {
    let bytes = raw.as_bytes();
    let year = digits(bytes, 0, 4)?;
    if bytes.get(4) != Some(&b'-') {
        return None;
    }
    let month = digits(bytes, 5, 2)?;
    if bytes.get(7) != Some(&b'-') {
        return None;
    }
    let day = digits(bytes, 8, 2)?;
    if !matches!(bytes.get(10), Some(b'T' | b't' | b' ')) {
        return None;
    }
    let hour = digits(bytes, 11, 2)?;
    if bytes.get(13) != Some(&b':') {
        return None;
    }
    let minute = digits(bytes, 14, 2)?;
    let mut index = 16;
    let mut second = 0;
    if bytes.get(index) == Some(&b':') {
        second = digits(bytes, index + 1, 2)?;
        index += 3;
    }
    if bytes.get(index) == Some(&b'.') {
        let start = index + 1;
        let mut end = start;
        while bytes.get(end).is_some_and(|b| b.is_ascii_digit()) {
            end += 1;
        }
        if end == start {
            return None;
        }
        index = end;
    }
    while bytes.get(index).is_some_and(|&b| is_ascii_trim(b)) {
        index += 1;
    }
    let mut offset_minutes = None;
    match bytes.get(index) {
        None => {}
        Some(b'Z' | b'z') => {
            offset_minutes = Some(0);
            index += 1;
        }
        Some(sign @ (b'+' | b'-')) => {
            let sign = *sign;
            let hours = digits(bytes, index + 1, 2)?;
            let mut cursor = index + 3;
            if bytes.get(cursor) == Some(&b':') {
                cursor += 1;
            }
            let minutes = digits(bytes, cursor, 2)?;
            cursor += 2;
            let magnitude = hours * 60 + minutes;
            offset_minutes = Some(if sign == b'-' { -magnitude } else { magnitude });
            index = cursor;
        }
        Some(_) => return None,
    }
    if index != bytes.len() {
        return None;
    }
    Some(CronParsed {
        fields: [year, month, day, hour, minute, second],
        offset_minutes,
    })
}

/// Dart `parseCronTimestamp` plan: `[-1]` decline, `[-2]` empty (null),
/// else `[matched, year, month, day, hour, minute, second, has_offset,
/// offset_minutes, source]` with source 0 zoneName, 1 utcOffset,
/// 2 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_timestamp_plan(raw: String, zone_name: String, has_zone_name: bool) -> Vec<i32> {
    if !raw.is_ascii() {
        return vec![-1];
    }
    let trimmed = trim_ascii(&raw);
    if trimmed.is_empty() {
        return vec![-2];
    }
    let zone_named = has_zone_name && !zone_name.is_empty();
    match parse_iso(trimmed) {
        None => vec![0, 0, 0, 0, 0, 0, 0, 0, 0, if has_zone_name { 0 } else { 2 }],
        Some(parsed) => {
            let source = if zone_named {
                0
            } else if parsed.offset_minutes.is_some() {
                1
            } else {
                2
            };
            let mut plan = vec![1];
            plan.extend(parsed.fields);
            plan.push(i32::from(parsed.offset_minutes.is_some()));
            plan.push(parsed.offset_minutes.unwrap_or(0));
            plan.push(source);
            plan
        }
    }
}

/// Dart `formatUtcOffset` for a whole-second offset.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_format_utc_offset(offset_seconds: i32) -> String {
    if offset_seconds == 0 {
        return "UTC".to_string();
    }
    let sign = if offset_seconds < 0 { '-' } else { '+' };
    let total = offset_seconds.unsigned_abs();
    format!("UTC{sign}{:02}:{:02}", total / 3600, (total / 60) % 60)
}

/// Dart `formatCronWallClock`.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_format_wall_clock(year: i32, month: i32, day: i32, hour: i32, minute: i32) -> String {
    format!("{year}-{month:02}-{day:02} {hour:02}:{minute:02}")
}

/// Dart `cronJobPaused`. `enabled_code`: 0 false, 1 true, -1 other.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_paused_plan(has_paused_at: bool, state: String, enabled_code: i32) -> i32 {
    i32::from(has_paused_at || state == "paused" || enabled_code == 0)
}

/// Dart `cronJobName` plan: `[]` decline, else `[code, value]` with
/// code 0 name, 1 id, 2 fallback (value empty).
#[flutter_rust_bridge::frb(sync)]
pub fn cron_name_plan(name: String, has_name: bool, id: String, has_id: bool) -> Vec<String> {
    if (has_name && !name.is_ascii()) || (has_id && !id.is_ascii()) {
        return Vec::new();
    }
    if has_name && !trim_ascii(&name).is_empty() {
        return vec!["0".to_string(), trim_ascii(&name).to_string()];
    }
    if has_id && !trim_ascii(&id).is_empty() {
        return vec!["1".to_string(), trim_ascii(&id).to_string()];
    }
    vec!["2".to_string(), String::new()]
}

/// Dart `cronJobPromptPreview`: `[]` decline, else `[preview]`.
/// ASCII only, so the Dart UTF-16 substring is a byte substring.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_prompt_preview(prompt: String, limit: i32) -> Vec<String> {
    if !prompt.is_ascii() || limit < 0 {
        return Vec::new();
    }
    let limit = limit as usize;
    if prompt.len() > limit {
        vec![format!("{}\u{2026}", &prompt[..limit])]
    } else {
        vec![prompt]
    }
}

fn days_from_civil(year: i64, month: i64, day: i64) -> i64 {
    // Howard Hinnant's algorithm, with Dart DateTime.utc overflow
    // normalization for out-of-range months and days.
    let total_months = year * 12 + (month - 1);
    let year = total_months.div_euclid(12);
    let month = total_months.rem_euclid(12) + 1;
    let adjusted_year = if month <= 2 { year - 1 } else { year };
    let era = adjusted_year.div_euclid(400);
    let year_of_era = adjusted_year - era * 400;
    let month_prime = if month > 2 { month - 3 } else { month + 9 };
    let day_of_year = (153 * month_prime + 2) / 5 + day - 1;
    let day_of_era = year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year;
    era * 146097 + day_of_era - 719468
}

fn ordering_seconds(parsed: &CronParsed) -> i64 {
    let [year, month, day, hour, minute, second] = parsed.fields;
    let days = days_from_civil(i64::from(year), i64::from(month), i64::from(day));
    let wall = days * 86400 + i64::from(hour) * 3600 + i64::from(minute) * 60 + i64::from(second);
    wall - i64::from(parsed.offset_minutes.unwrap_or(0)) * 60
}

/// Dart `partitionCronJobs` plan: `[-1]` decline, else
/// `[upcoming_count, upcoming indices..., inactive indices...]`.
/// Upcoming order is earliest ordering key first; exact ties decline
/// because Dart `List.sort` is not stable.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_partition_plan(raws: Vec<String>, has_raw: Vec<bool>) -> Vec<i32> {
    if raws.len() != has_raw.len() {
        return vec![-1];
    }
    let mut upcoming: Vec<(i64, usize)> = Vec::new();
    let mut inactive: Vec<usize> = Vec::new();
    for (index, raw) in raws.iter().enumerate() {
        if !has_raw[index] {
            inactive.push(index);
            continue;
        }
        if !raw.is_ascii() {
            return vec![-1];
        }
        let trimmed = trim_ascii(raw);
        if trimmed.is_empty() {
            inactive.push(index);
            continue;
        }
        let key = match parse_iso(trimmed) {
            Some(parsed) => ordering_seconds(&parsed),
            // Dart orderingKey for an unparseable clock: DateTime.utc(9999).
            None => days_from_civil(9999, 1, 1) * 86400,
        };
        upcoming.push((key, index));
    }
    upcoming.sort_by_key(|entry| entry.0);
    if upcoming.windows(2).any(|pair| pair[0].0 == pair[1].0) {
        return vec![-1];
    }
    let mut plan = vec![upcoming.len() as i32];
    plan.extend(upcoming.iter().map(|entry| entry.1 as i32));
    plan.extend(inactive.iter().map(|index| *index as i32));
    plan
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn timestamp_plans_match_dart() {
        assert_eq!(
            cron_timestamp_plan("2026-11-09T09:00:00+11:00".into(), String::new(), false),
            vec![1, 2026, 11, 9, 9, 0, 0, 1, 660, 1]
        );
        assert_eq!(
            cron_timestamp_plan(
                " 2026-11-09 09:00Z ".into(),
                "Australia/Sydney".into(),
                true
            ),
            vec![1, 2026, 11, 9, 9, 0, 0, 1, 0, 0]
        );
        assert_eq!(
            cron_timestamp_plan("2026-11-09T09:00".into(), String::new(), false),
            vec![1, 2026, 11, 9, 9, 0, 0, 0, 0, 2]
        );
        assert_eq!(
            cron_timestamp_plan("not a date".into(), String::new(), false),
            vec![0, 0, 0, 0, 0, 0, 0, 0, 0, 2]
        );
        assert_eq!(
            cron_timestamp_plan("   ".into(), String::new(), false),
            vec![-2]
        );
        assert_eq!(
            cron_timestamp_plan("2026-11-09T09:00:00.5-0530".into(), String::new(), false),
            vec![1, 2026, 11, 9, 9, 0, 0, 1, -330, 1]
        );
    }

    #[test]
    fn formats_and_small_plans_match_dart() {
        assert_eq!(cron_format_utc_offset(0), "UTC");
        assert_eq!(cron_format_utc_offset(11 * 3600), "UTC+11:00");
        assert_eq!(cron_format_utc_offset(-(5 * 3600 + 30 * 60)), "UTC-05:30");
        assert_eq!(cron_format_utc_offset(-30), "UTC-00:00");
        assert_eq!(cron_format_wall_clock(2026, 1, 2, 3, 4), "2026-01-02 03:04");
        assert_eq!(cron_paused_plan(false, "paused".into(), 1), 1);
        assert_eq!(cron_paused_plan(false, "scheduled".into(), 0), 1);
        assert_eq!(cron_paused_plan(false, "scheduled".into(), -1), 0);
        assert_eq!(
            cron_name_plan("  Job ".into(), true, "id".into(), true),
            vec!["0".to_string(), "Job".to_string()]
        );
        assert_eq!(
            cron_prompt_preview("abcdef".into(), 3),
            vec!["abc\u{2026}".to_string()]
        );
    }

    #[test]
    fn partition_orders_by_instant() {
        let plan = cron_partition_plan(
            vec![
                "2026-11-09T09:00:00+11:00".into(),
                String::new(),
                "2026-11-08T23:00:00Z".into(),
                "garbage".into(),
            ],
            vec![true, false, true, true],
        );
        // 09:00+11:00 is 22:00Z, before 23:00Z; garbage sorts at 9999.
        assert_eq!(plan, vec![3, 0, 2, 3, 1]);
        let tie = cron_partition_plan(
            vec![
                "2026-11-09T09:00:00Z".into(),
                "2026-11-09T10:00:00+01:00".into(),
            ],
            vec![true, true],
        );
        assert_eq!(tie, vec![-1]);
    }
}
