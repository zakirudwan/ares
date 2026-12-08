//! Sandboxed renderer intent gate and provider logo resolution.
//!
//! Dart keeps the message map, token comparison inputs, widget
//! delivery and the original logic as fallback. Non-ASCII text
//! declines so Dart Unicode trim and lowercase stay exact.

const MAX_INTENT_LENGTH: i32 = 500;
const INTENT_THROTTLE_MS: f64 = 1000.0;
const MIN_FRAME_HEIGHT: i32 = 120;
const MAX_FRAME_HEIGHT: i32 = 1200;

/// Opaque origin naming one widget frame.
#[flutter_rust_bridge::frb(sync)]
pub fn widget_origin(widget_id: String) -> String {
    format!("opaque://widget/{widget_id}")
}

/// 1 when a posted intent id is usable: an int whose Dart
/// bitLength is under 53.
#[flutter_rust_bridge::frb(sync)]
pub fn intent_id_code(is_int: bool, bit_length: i32) -> i32 {
    if is_int && bit_length < 53 {
        1
    } else {
        0
    }
}

/// Trimmed intent prompt: [trimmed], [] when empty after trim,
/// [""] decline for non-ASCII so Dart Unicode trim applies.
#[flutter_rust_bridge::frb(sync)]
pub fn intent_trimmed_prompt(prompt: String) -> Vec<String> {
    if !prompt.is_ascii() {
        return vec![String::new()];
    }
    let trimmed = prompt.trim_matches(|c: char| {
        matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r')
    });
    if trimmed.is_empty() {
        Vec::new()
    } else {
        vec![trimmed.to_string()]
    }
}

/// Intent gate decision as [code, retry_after_ms, max_length]:
/// 0 ignore, 1 accepted, 2 no_gesture, 3 invalid, 4 too_long,
/// 5 throttled. `prompt_len` is the trimmed length, -1 when the
/// prompt was missing, non-string or empty.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn intent_decision_plan(
    is_map: bool,
    type_ok: bool,
    token_ok: bool,
    origin_ok: bool,
    user_gesture: bool,
    prompt_len: i32,
    in_flight: bool,
    now_ms: f64,
    last_accepted_at_ms: f64,
) -> Vec<i32> {
    if !is_map || !type_ok || !token_ok || !origin_ok {
        return vec![0, 0, 0];
    }
    if !user_gesture {
        return vec![2, 0, 0];
    }
    if prompt_len < 0 {
        return vec![3, 0, 0];
    }
    if prompt_len > MAX_INTENT_LENGTH {
        return vec![4, 0, MAX_INTENT_LENGTH];
    }
    if in_flight {
        return vec![5, INTENT_THROTTLE_MS as i32, 0];
    }
    if last_accepted_at_ms > 0.0 {
        let elapsed = now_ms - last_accepted_at_ms;
        if elapsed < INTENT_THROTTLE_MS {
            return vec![5, (INTENT_THROTTLE_MS - elapsed) as i32, 0];
        }
    }
    vec![1, 0, 0]
}

/// Directive frame height: [clamped], [] for null, empty or
/// unparseable, [-1] decline for non-ASCII. Mirrors Dart
/// int.tryParse: surrounding whitespace, optional sign, 0x hex,
/// overflow is unparseable.
#[flutter_rust_bridge::frb(sync)]
pub fn directive_frame_height_plan(raw: Option<String>) -> Vec<i32> {
    let Some(raw) = raw else {
        return Vec::new();
    };
    if raw.is_empty() {
        return Vec::new();
    }
    if !raw.is_ascii() {
        return vec![-1];
    }
    let text = raw.trim_matches(|c: char| {
        matches!(c, ' ' | '\t' | '\n' | '\x0b' | '\x0c' | '\r')
    });
    let (sign, rest) = match text.strip_prefix('-') {
        Some(rest) => (-1i64, rest),
        None => (1i64, text.strip_prefix('+').unwrap_or(text)),
    };
    let parsed = if let Some(hex) = rest
        .strip_prefix("0x")
        .or_else(|| rest.strip_prefix("0X"))
    {
        i64::from_str_radix(hex, 16).ok()
    } else if !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()) {
        rest.parse::<i64>().ok()
    } else {
        None
    };
    match parsed.and_then(|value| value.checked_mul(sign)) {
        Some(value) => vec![value.clamp(MIN_FRAME_HEIGHT as i64, MAX_FRAME_HEIGHT as i64) as i32],
        None => Vec::new(),
    }
}

/// Bundled brand key for a provider, falling back to the model
/// family for generic gateway slugs. Empty string declines
/// non-ASCII so Dart Unicode lowercase stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_logo_key(provider: String, model: String) -> String {
    if !provider.is_ascii() || !model.is_ascii() {
        return String::new();
    }
    let p: String = provider
        .to_ascii_lowercase()
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect();
    let m = model.to_ascii_lowercase();
    let has_any = |value: &str, needles: &[&str]| {
        needles.iter().any(|needle| value.contains(needle))
    };
    let provider_rules: &[(&[&str], &str)] = &[
        (&["nous", "hermes"], "nous"),
        (&["openrouter"], "openrouter"),
        (&["copilot", "github"], "copilot"),
        (&["anthropic", "claude"], "anthropic"),
        (&["openai", "codex", "gpt", "azure"], "openai"),
        (&["xai", "cursor", "grok"], "xai"),
        (&["google", "gemini", "vertex"], "google"),
        (&["moonshot", "kimi"], "moonshot"),
        (&["deepseek"], "deepseek"),
        (&["qwen"], "qwen"),
        (&["groq"], "groq"),
        (&["mistral"], "mistral"),
        (&["ollama"], "ollama"),
        (&["together"], "together"),
        (&["zhipu", "zai"], "zhipu"),
        (&["minimax"], "minimax"),
        (&["perplexity"], "perplexity"),
        (&["cohere"], "cohere"),
        (&["fireworks"], "fireworks"),
        (&["meta", "llama"], "meta"),
    ];
    for (needles, key) in provider_rules {
        if has_any(&p, needles) {
            return (*key).to_string();
        }
    }
    let model_rules: &[(&[&str], &str)] = &[
        (&["hermes"], "nous"),
        (&["claude"], "anthropic"),
        (&["gpt", "codex"], "openai"),
        (&["grok"], "xai"),
        (&["gemini"], "google"),
        (&["kimi"], "moonshot"),
        (&["deepseek"], "deepseek"),
        (&["qwen"], "qwen"),
        (&["mistral"], "mistral"),
        (&["ollama"], "ollama"),
        (&["minimax"], "minimax"),
        (&["llama"], "meta"),
    ];
    for (needles, key) in model_rules {
        if has_any(&m, needles) {
            return (*key).to_string();
        }
    }
    "hermes".to_string()
}

/// 1 when the logo is monochrome and takes the text tint.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_logo_monochrome_code(key: String) -> i32 {
    match key.as_str() {
        "openai" | "xai" | "moonshot" | "openrouter" | "nous"
        | "copilot" | "ollama" | "fireworks" | "hermes" => 1,
        _ => 0,
    }
}

/// Asset path for a resolved logo key.
#[flutter_rust_bridge::frb(sync)]
pub fn provider_logo_asset(key: String) -> String {
    if key == "hermes" {
        "assets/icon/ares_mark_white.png".to_string()
    } else {
        format!("assets/providers/{key}.png")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn render_decisions() {
        assert_eq!(widget_origin("w1".into()), "opaque://widget/w1");
        assert_eq!(intent_id_code(true, 52), 1);
        assert_eq!(intent_id_code(true, 53), 0);
        assert_eq!(intent_id_code(false, 1), 0);
        assert_eq!(intent_trimmed_prompt("  hi ".into()), vec!["hi"]);
        assert!(intent_trimmed_prompt("   ".into()).is_empty());
        assert_eq!(intent_trimmed_prompt("hé".into()), vec![""]);
        let base = |gesture, len, flight, now, last| {
            intent_decision_plan(
                true, true, true, true, gesture, len, flight, now as f64,
                last as f64,
            )
        };
        assert_eq!(
            intent_decision_plan(
                false, true, true, true, true, 2, false, 0.0, 0.0
            ),
            vec![0, 0, 0]
        );
        assert_eq!(base(false, 2, false, 0, 0), vec![2, 0, 0]);
        assert_eq!(base(true, -1, false, 0, 0), vec![3, 0, 0]);
        assert_eq!(base(true, 501, false, 0, 0), vec![4, 0, 500]);
        assert_eq!(base(true, 2, true, 0, 0), vec![5, 1000, 0]);
        assert_eq!(base(true, 2, false, 1400, 1000), vec![5, 600, 0]);
        assert_eq!(base(true, 2, false, 2000, 1000), vec![1, 0, 0]);
        assert_eq!(directive_frame_height_plan(None), Vec::<i32>::new());
        assert_eq!(
            directive_frame_height_plan(Some("".into())),
            Vec::<i32>::new()
        );
        assert_eq!(directive_frame_height_plan(Some("50".into())), vec![120]);
        assert_eq!(
            directive_frame_height_plan(Some(" 0x1F4 ".into())),
            vec![500]
        );
        assert_eq!(
            directive_frame_height_plan(Some("9999".into())),
            vec![1200]
        );
        assert_eq!(
            directive_frame_height_plan(Some("12px".into())),
            Vec::<i32>::new()
        );
        assert_eq!(directive_frame_height_plan(Some("é".into())), vec![-1]);
    }

    #[test]
    fn provider_decisions() {
        assert_eq!(
            provider_logo_key("openai-codex".into(), "".into()),
            "openai"
        );
        assert_eq!(provider_logo_key("cursor".into(), "".into()), "xai");
        assert_eq!(
            provider_logo_key("custom".into(), "claude-opus-4".into()),
            "anthropic"
        );
        assert_eq!(
            provider_logo_key("custom".into(), "gpt-5-mini".into()),
            "openai"
        );
        assert_eq!(
            provider_logo_key("custom".into(), "hermes-4".into()),
            "nous"
        );
        assert_eq!(provider_logo_key("custom".into(), "".into()), "hermes");
        assert_eq!(provider_logo_key("café".into(), "".into()), "");
        assert_eq!(provider_logo_monochrome_code("openai".into()), 1);
        assert_eq!(provider_logo_monochrome_code("anthropic".into()), 0);
        assert_eq!(
            provider_logo_asset("hermes".into()),
            "assets/icon/ares_mark_white.png"
        );
        assert_eq!(
            provider_logo_asset("openai".into()),
            "assets/providers/openai.png"
        );
    }
}
