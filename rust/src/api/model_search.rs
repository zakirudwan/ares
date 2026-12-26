//! Model capability and session-search decisions.
//! Dart keeps HTTP, preferences, objects, l10n and the original
//! implementations as fallback. Non-ASCII input declines (-1 / [""])
//! wherever Dart trim/lowercase/compareTo Unicode semantics could differ.

fn ascii_trim(s: &str) -> Option<&str> {
    if !s.is_ascii() {
        return None;
    }
    Some(s.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r')))
}

/// ngIsOnDeviceProvider: 1 on-device, 0 not, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn on_device_provider_code(provider: Option<String>) -> i32 {
    let Some(provider) = provider else { return 0 };
    let Some(slug) = ascii_trim(&provider) else { return -1 };
    let slug = slug.to_ascii_lowercase();
    i32::from(matches!(
        slug.as_str(),
        "ares-local" | "custom:ares-local" | "custom-ares-local"
    ))
}

/// _string helper: [] null/empty, [""] decline, [trimmed] value.
#[flutter_rust_bridge::frb(sync)]
pub fn trimmed_string_plan(value: Option<String>) -> Vec<String> {
    let Some(value) = value else { return Vec::new() };
    match ascii_trim(&value) {
        None => vec![String::new()],
        Some("") => Vec::new(),
        Some(t) => vec![t.to_string()],
    }
}

/// NgModelCapabilities.load gate: 0 return settled, 1 return pending,
/// 2 proceed. age_ms is 30000 when there was no previous attempt;
/// a real negative age (clock skew) is <30s, matching Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn capability_load_gate_code(
    disposed: bool,
    force: bool,
    pending: bool,
    loaded: bool,
    has_error: bool,
    age_ms: i64,
) -> i32 {
    if disposed {
        return 0;
    }
    if !force && pending {
        return 1;
    }
    if !force && loaded && (!has_error || age_ms < 30_000) {
        return 0;
    }
    2
}

/// isProviderOffered as 1/0.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_offered_code(
    provider_present: bool,
    loaded: bool,
    inventory_loaded: bool,
    contains: bool,
) -> i32 {
    i32::from(!provider_present || !loaded || !inventory_loaded || contains)
}

/// forModel plan: [kind, on_device, tools, foreground_only].
/// kind 0 = unknown capability, 1 = normal. tools: 0 unknown, 1 none,
/// 2 available. meta_* are tri-state (-1 absent, 0 false, 1 true);
/// enabled_count is -1 when toolsets are unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn capability_plan(
    meta_on_device: i32,
    meta_tools: i32,
    meta_background: i32,
    slug_on_device: bool,
    enabled_count: i32,
    loaded: bool,
    meta_present: bool,
) -> Vec<i32> {
    let on_device = match meta_on_device {
        0 => false,
        1 => true,
        _ => slug_on_device,
    };
    let background = match meta_background {
        0 => false,
        1 => true,
        _ => !on_device,
    };
    let tools = if meta_tools == 0 || (meta_tools < 0 && on_device) {
        1
    } else if enabled_count >= 0 {
        if enabled_count == 0 { 1 } else { 2 }
    } else {
        0
    };
    if !loaded && !meta_present && !on_device {
        return vec![0, 0, 0, 0];
    }
    vec![1, i32::from(on_device), tools, i32::from(!background)]
}

/// ngToolsetList; None declines (negative max throws in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn toolset_list(labels: Vec<String>, max: i32) -> Option<String> {
    if max < 0 {
        return None;
    }
    let max = max as usize;
    if labels.len() <= max {
        Some(labels.join(", "))
    } else {
        Some(format!("{}, \u{2026}", labels[..max].join(", ")))
    }
}

/// ngLocalGreeting branch: 0 provider-required, 1 on-device, 2 checking,
/// 3 tools, 4 no-tools. tools uses the capability_plan encoding.
#[flutter_rust_bridge::frb(sync)]
pub fn greeting_code(
    route_on_device: bool,
    offered: bool,
    cap_on_device: bool,
    name_present: bool,
    loaded: bool,
    confirmed_model_info: bool,
    tools: i32,
) -> i32 {
    if route_on_device && !offered {
        return 0;
    }
    if cap_on_device {
        return 1;
    }
    if !name_present {
        return if loaded && confirmed_model_info { 0 } else { 2 };
    }
    match tools {
        2 => 3,
        1 => 4,
        _ => 2,
    }
}

/// SessionSearchModeCodec.fromStorage: 0 local, 1 server, 2 ai, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn search_mode_code(raw: Option<String>) -> i32 {
    let Some(raw) = raw else { return 0 };
    match ascii_trim(&raw) {
        None => -1,
        Some("server") => 1,
        Some("ai") => 2,
        Some(_) => 0,
    }
}

/// SessionSearchMode.storageValue; empty declines unknown indexes.
#[flutter_rust_bridge::frb(sync)]
pub fn search_mode_value(index: i32) -> String {
    match index {
        0 => "local".to_string(),
        1 => "server".to_string(),
        2 => "ai".to_string(),
        _ => String::new(),
    }
}

/// AiSearchModel.isRecommended: 1/0, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_model_recommended_code(model: String) -> i32 {
    if !model.is_ascii() {
        return -1;
    }
    i32::from(model.to_ascii_lowercase().contains("gpt-oss-20b"))
}

/// configuredFromOptions sort: indexes into providers/models, recommended
/// first then provider then model. [-1] declines ragged/non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_choices_sort_plan(providers: Vec<String>, models: Vec<String>) -> Vec<i32> {
    if providers.len() != models.len()
        || providers.iter().chain(models.iter()).any(|s| !s.is_ascii())
    {
        return vec![-1];
    }
    // Precompute recommended once: allocating a lowercase copy inside the
    // sort comparator cost 2 allocs per comparison. Models stay untouched
    // because the model tie-break below is case-sensitive.
    let recommended: Vec<bool> = models
        .iter()
        .map(|m| {
            m.as_bytes()
                .windows(11)
                .any(|w| w.eq_ignore_ascii_case(b"gpt-oss-20b"))
        })
        .collect();
    let mut idx: Vec<usize> = (0..providers.len()).collect();
    idx.sort_by(|&a, &b| {
        recommended[b]
            .cmp(&recommended[a])
            .then_with(|| providers[a].cmp(&providers[b]))
            .then_with(|| models[a].cmp(&models[b]))
    });
    idx.into_iter().map(|i| i as i32).collect()
}

/// readAiModel: [] null, [""] decline, [provider, model] trimmed pair.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_model_read_plan(provider: Option<String>, model: Option<String>) -> Vec<String> {
    let (Some(provider), Some(model)) = (provider, model) else {
        return Vec::new();
    };
    match (ascii_trim(&provider), ascii_trim(&model)) {
        (Some(p), Some(m)) if !p.is_empty() && !m.is_empty() => {
            vec![p.to_string(), m.to_string()]
        }
        (Some(_), Some(_)) => Vec::new(),
        _ => vec![String::new()],
    }
}

fn encode_component(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'!'
            | b'~' | b'*' | b'\'' | b'(' | b')' => out.push(b as char),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

/// SessionSearchPreferences._key (Uri.encodeComponent namespace).
#[flutter_rust_bridge::frb(sync)]
pub fn search_pref_key(identity: String, field: String) -> String {
    format!("session_search.{}.{field}", encode_component(&identity))
}

fn json_string(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{08}' => out.push_str("\\b"),
            '\u{0c}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn json_opt(s: &Option<String>) -> String {
    match s {
        None => "null".to_string(),
        Some(v) => json_string(v),
    }
}

/// sessionSearchIdentity: v2: plus jsonEncode of the scope list.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn search_identity(
    id: String,
    base_url: String,
    gateway_prefix: Option<String>,
    desktop_gateway_url: Option<String>,
    dashboard_prefix: Option<String>,
    dashboard_port: i32,
    gateway_profile: Option<String>,
) -> String {
    format!(
        "v2:[{},{},{},{},{},{},{}]",
        json_string(&id),
        json_string(&base_url),
        json_opt(&gateway_prefix),
        json_opt(&desktop_gateway_url),
        json_opt(&dashboard_prefix),
        dashboard_port,
        json_opt(&gateway_profile),
    )
}

// mcap_* leftover decisions: flag/code/count only. Text/id/labels, equality,
// trim, casts, whereType and identical stay Dart (bool inputs).
macro_rules! mcap_code { ($name:ident, $($a:ident : $t:ty),+; $body:expr) => {
    #[flutter_rust_bridge::frb(sync)]
    pub fn $name($($a: $t),+) -> i64 { $body }
}}
/// _ProviderRuntime.parse plan: [present, on_device, tools, background]
/// tri-state -1 absent / 0 false / 1 true; non-Map present=0.
#[flutter_rust_bridge::frb(sync)]
pub fn mcap_runtime_parse_plan(
    is_map: bool,
    on_device_code: i64,
    tools_code: i64,
    background_code: i64,
) -> Vec<i64> {
    if is_map {
        vec![1, on_device_code, tools_code, background_code]
    } else {
        vec![0, -1, -1, -1]
    }
}
/// load().whenComplete plan: [clear_pending, notify].
#[flutter_rust_bridge::frb(sync)]
pub fn mcap_load_complete_plan(
    identical_pending: bool,
    disposed: bool,
    generation_eq: bool,
) -> Vec<i64> {
    vec![
        i64::from(identical_pending),
        i64::from(!disposed && generation_eq),
    ]
}
mcap_code!(mcap_failure_keep_code, has_failure: bool; i64::from(has_failure));
mcap_code!(mcap_inventory_rows_code, rows_is_list: bool; i64::from(rows_is_list));
// Inventory row bitmask: 1 add offered, 2 store meta; both need slug.
mcap_code!(mcap_inventory_row_code, slug_present: bool, meta_present: bool;
    if slug_present { 1 + if meta_present { 2 } else { 0 } } else { 0 });
mcap_code!(mcap_load_commit_code, disposed: bool, generation_eq: bool;
    i64::from(!disposed && generation_eq));
mcap_code!(mcap_toolsets_status_code, status: i64; i64::from(status == 200));
mcap_code!(mcap_toolsets_decode_code, decoded_is_list: bool; i64::from(decoded_is_list));
mcap_code!(mcap_toolset_row_code, enabled_is_true: bool, label_present: bool, name_present: bool;
    i64::from(enabled_is_true && (label_present || name_present)));
mcap_code!(mcap_labels_code, tools_code: i64, toolsets_present: bool;
    i64::from(tools_code == 2 && toolsets_present));

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn capability_decisions() {
        assert_eq!(on_device_provider_code(Some(" Custom:Ares-Local ".into())), 1);
        assert_eq!(on_device_provider_code(Some("openai".into())), 0);
        assert_eq!(on_device_provider_code(None), 0);
        assert_eq!(on_device_provider_code(Some("arès-local".into())), -1);
        assert_eq!(trimmed_string_plan(Some(" x ".into())), vec!["x"]);
        assert!(trimmed_string_plan(Some("  ".into())).is_empty());
        assert_eq!(trimmed_string_plan(Some("é".into())), vec![""]);
        assert_eq!(capability_load_gate_code(false, false, true, true, false, -1), 1);
        assert_eq!(capability_load_gate_code(false, false, false, true, true, 100), 0);
        assert_eq!(capability_load_gate_code(false, false, false, true, true, 30_000), 2);
        assert_eq!(capability_load_gate_code(true, true, false, false, false, -1), 0);
        // clock skew: negative real age is <30s, retry held (Dart parity)
        assert_eq!(capability_load_gate_code(false, false, false, true, true, -5), 0);
        // no-attempt sentinel 30000: proceed
        assert_eq!(capability_load_gate_code(false, false, false, true, true, 30_000), 2);
        assert_eq!(provider_offered_code(true, true, true, false), 0);
        assert_eq!(provider_offered_code(false, true, true, false), 1);
        // on-device, no meta: tools none, foreground only
        assert_eq!(capability_plan(-1, -1, -1, true, 3, true, false), vec![1, 1, 1, 1]);
        // cloud with toolsets
        assert_eq!(capability_plan(-1, -1, -1, false, 2, true, false), vec![1, 0, 2, 0]);
        // not loaded, no meta, cloud: unknown
        assert_eq!(capability_plan(-1, -1, -1, false, -1, false, false), vec![0, 0, 0, 0]);
        // meta tools=false wins over enabled toolsets
        assert_eq!(capability_plan(0, 0, 1, true, 2, true, true), vec![1, 0, 1, 0]);
        assert_eq!(toolset_list(vec!["a".into(), "b".into()], 4).unwrap(), "a, b");
        assert_eq!(
            toolset_list((0..6).map(|i| i.to_string()).collect(), 4).unwrap(),
            "0, 1, 2, 3, \u{2026}"
        );
        assert_eq!(toolset_list(vec![], -1), None);
        assert_eq!(greeting_code(true, false, true, true, true, true, 1), 0);
        assert_eq!(greeting_code(false, true, false, false, true, true, 0), 0);
        assert_eq!(greeting_code(false, true, false, false, false, false, 0), 2);
        assert_eq!(greeting_code(false, true, false, true, true, true, 2), 3);
        assert_eq!(greeting_code(false, true, false, true, true, true, 1), 4);
    }

    #[test]
    fn mcap_decisions() {
        assert_eq!(mcap_runtime_parse_plan(true, 1, -1, 0), vec![1, 1, -1, 0]);
        assert_eq!(mcap_runtime_parse_plan(false, 1, 1, 1), vec![0, -1, -1, -1]);
        assert_eq!(mcap_load_complete_plan(true, false, true), vec![1, 1]);
        assert_eq!(mcap_load_complete_plan(false, true, true), vec![0, 0]);
        assert_eq!(mcap_load_complete_plan(true, false, false), vec![1, 0]);
        assert_eq!(mcap_failure_keep_code(false), 0);
        assert_eq!(mcap_failure_keep_code(true), 1);
        assert_eq!(mcap_inventory_rows_code(true), 1);
        assert_eq!(mcap_inventory_row_code(true, true), 3);
        assert_eq!(mcap_inventory_row_code(true, false), 1);
        assert_eq!(mcap_inventory_row_code(false, true), 0);
        assert_eq!(mcap_load_commit_code(false, true), 1);
        assert_eq!(mcap_load_commit_code(true, true), 0);
        assert_eq!(mcap_toolsets_status_code(200), 1);
        assert_eq!(mcap_toolsets_status_code(500), 0);
        assert_eq!(mcap_toolsets_decode_code(false), 0);
        assert_eq!(mcap_toolset_row_code(true, false, true), 1);
        assert_eq!(mcap_toolset_row_code(true, false, false), 0);
        assert_eq!(mcap_toolset_row_code(false, true, true), 0);
        assert_eq!(mcap_labels_code(2, true), 1);
        assert_eq!(mcap_labels_code(1, true), 0);
        assert_eq!(mcap_labels_code(2, false), 0);
    }

    #[test]
    fn search_decisions() {
        assert_eq!(search_mode_code(Some(" server ".into())), 1);
        assert_eq!(search_mode_code(Some("ai".into())), 2);
        assert_eq!(search_mode_code(Some("semantic-v9".into())), 0);
        assert_eq!(search_mode_code(None), 0);
        assert_eq!(search_mode_code(Some("sérver".into())), -1);
        assert_eq!(search_mode_value(1), "server");
        assert_eq!(search_mode_value(9), "");
        assert_eq!(ai_model_recommended_code("OpenAI/GPT-OSS-20B".into()), 1);
        assert_eq!(ai_model_recommended_code("gpt-oss-120b".into()), 0);
        let plan = ai_choices_sort_plan(
            vec!["b".into(), "a".into(), "a".into()],
            vec!["gpt-oss-20b".into(), "z".into(), "a".into()],
        );
        assert_eq!(plan, vec![0, 2, 1]);
        assert_eq!(ai_choices_sort_plan(vec!["a".into()], vec![]), vec![-1]);
        // Mixed-case embedded needle beats alphabetically earlier provider.
        assert_eq!(
            ai_choices_sort_plan(
                vec!["a".into(), "z".into()],
                vec!["plain".into(), "xGPT-OSS-20By".into()],
            ),
            vec![1, 0]
        );
        // Partial needle is not recommended.
        assert_eq!(
            ai_choices_sort_plan(
                vec!["b".into(), "a".into()],
                vec!["gpt-oss-20".into(), "plain".into()],
            ),
            vec![1, 0]
        );
        // Full tie keeps input order (stable sort).
        assert_eq!(
            ai_choices_sort_plan(
                vec!["a".into(), "a".into(), "a".into()],
                vec!["m".into(), "m".into(), "m".into()],
            ),
            vec![0, 1, 2]
        );
        assert_eq!(
            ai_choices_sort_plan(vec!["a".into()], vec!["é".into()]),
            vec![-1]
        );
        assert!(ai_choices_sort_plan(vec![], vec![]).is_empty());
        // Model tie-break stays case-sensitive ('B' < 'a').
        assert_eq!(
            ai_choices_sort_plan(
                vec!["a".into(), "a".into()],
                vec!["a-model".into(), "B-model".into()],
            ),
            vec![1, 0]
        );
        assert_eq!(
            ai_model_read_plan(Some(" p ".into()), Some(" m ".into())),
            vec!["p", "m"]
        );
        assert!(ai_model_read_plan(Some(" ".into()), Some("m".into())).is_empty());
        assert_eq!(ai_model_read_plan(Some("é".into()), Some("m".into())), vec![""]);
        assert_eq!(
            search_pref_key("v2:[\"a/b\"]".into(), "mode".into()),
            "session_search.v2%3A%5B%22a%2Fb%22%5D.mode"
        );
        assert_eq!(
            search_identity(
                "id\"1".into(),
                "https://h:9119".into(),
                None,
                Some("https://d".into()),
                None,
                9119,
                Some("sol".into()),
            ),
            "v2:[\"id\\\"1\",\"https://h:9119\",null,\"https://d\",null,9119,\"sol\"]"
        );
    }
}
