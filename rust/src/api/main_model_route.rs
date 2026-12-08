//! Main model endpoint route plans.
//!
//! The reviewed canonical endpoint allowlist and the route
//! classification move to Rust. Dart keeps the original logic
//! as fallback and declines non-ASCII input so Dart Unicode
//! trim and lowercase semantics stay authoritative there.

const CANONICAL_ENDPOINTS: &[(&str, &str)] = &[
    ("nous", "https://inference-api.nousresearch.com/v1"),
    ("openrouter", "https://openrouter.ai/api/v1"),
    ("vercel", "https://ai-gateway.vercel.sh/v1"),
    ("opencode", "https://opencode.ai/zen/v1"),
    ("opencode-go", "https://opencode.ai/zen/go/v1"),
    ("kilo", "https://api.kilo.ai/api/gateway"),
    ("openai-api", "https://api.openai.com/v1"),
    ("openai-codex", "https://chatgpt.com/backend-api/codex"),
    ("anthropic", "https://api.anthropic.com"),
    ("deepseek", "https://api.deepseek.com/v1"),
    ("xai", "https://api.x.ai/v1"),
    ("xai-oauth", "https://api.x.ai/v1"),
    ("qwen-oauth", "https://portal.qwen.ai/v1"),
    ("gemini", "https://generativelanguage.googleapis.com/v1beta"),
    ("zai", "https://api.z.ai/api/paas/v4"),
    ("minimax", "https://api.minimax.io/anthropic"),
    ("minimax-oauth", "https://api.minimax.io/anthropic"),
    ("minimax-cn", "https://api.minimaxi.com/anthropic"),
    ("alibaba", "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"),
    ("alibaba-coding-plan", "https://coding-intl.dashscope.aliyuncs.com/v1"),
    ("nvidia", "https://integrate.api.nvidia.com/v1"),
    ("huggingface", "https://router.huggingface.co/v1"),
    ("xiaomi", "https://api.xiaomimimo.com/v1"),
    ("tencent-tokenhub", "https://tokenhub.tencentmaas.com/v1"),
    ("tencent-tokenplan", "https://api.lkeap.cloud.tencent.com/plan/anthropic"),
    ("stepfun", "https://api.stepfun.ai/step_plan/v1"),
    ("arcee", "https://api.arcee.ai/api/v1"),
    ("gmi", "https://api.gmi-serving.com/v1"),
    ("actual", "https://api.actual.inc/v1"),
    ("ollama-cloud", "https://ollama.com/v1"),
    ("commandcode", "https://api.commandcode.ai/provider/v1"),
    ("deepinfra", "https://api.deepinfra.com/v1/openai"),
    ("fireworks", "https://api.fireworks.ai/inference/v1"),
    ("nebius-token-factory", "https://api.tokenfactory.nebius.com/v1"),
    ("novita", "https://api.novita.ai/openai/v1"),
    ("upstage", "https://api.upstage.ai/v1"),
];

fn ascii_only(values: &[&str]) -> bool {
    values.iter().all(|v| v.is_ascii())
}

fn canonical(provider: &str) -> Option<&'static str> {
    CANONICAL_ENDPOINTS
        .iter()
        .find(|(name, _)| *name == provider)
        .map(|(_, url)| *url)
}

/// Custom-endpoint plan: 1 custom, 0 standard, -1 decline
/// non-ASCII input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn main_model_custom_endpoint_code(provider: String, base_url: String) -> i32 {
    if !ascii_only(&[&provider, &base_url]) {
        return -1;
    }
    if provider == "custom" || provider == "local" || provider.starts_with("custom:") {
        return 1;
    }
    if base_url.is_empty() {
        return 0;
    }
    match canonical(&provider) {
        None => 1,
        Some(url) => i32::from(base_url.trim_end_matches('/') != url),
    }
}

/// Unnamed-endpoint provider plan: 1 yes, 0 no, -1 decline
/// non-ASCII input to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn unnamed_endpoint_provider_code(provider: String) -> i32 {
    if !provider.is_ascii() {
        return -1;
    }
    let name = provider.trim().to_ascii_lowercase();
    i32::from(matches!(
        name.as_str(),
        "custom" | "local" | "ollama" | "vllm" | "llamacpp" | "llama.cpp" | "llama-cpp"
    ))
}

/// Normalised endpoint address, or None to decline non-ASCII
/// input to the Dart original. Dart passes an empty string
/// for non-string input, which normalises to empty here too.
#[flutter_rust_bridge::frb(sync)]
pub fn normalise_endpoint_address_plan(raw: String) -> Option<String> {
    if !raw.is_ascii() {
        return None;
    }
    Some(
        raw.trim()
            .trim_end_matches('/')
            .to_ascii_lowercase(),
    )
}

/// Reviewed-standard plan: 1 standard, 0 not standard,
/// 2 no reviewed address, -1 decline non-ASCII input.
#[flutter_rust_bridge::frb(sync)]
pub fn reviewed_standard_endpoint_code(provider: String, base_url: String) -> i32 {
    if !ascii_only(&[&provider, &base_url]) {
        return -1;
    }
    let name = provider.trim().to_ascii_lowercase();
    match canonical(&name) {
        None => 2,
        Some(url) => {
            let given = base_url.trim().trim_end_matches('/').to_ascii_lowercase();
            let known = url.trim().trim_end_matches('/').to_ascii_lowercase();
            i32::from(given == known)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn main_model_route_matches_dart() {
        assert_eq!(CANONICAL_ENDPOINTS.len(), 36);
        assert_eq!(
            main_model_custom_endpoint_code("custom".into(), "".into()),
            1
        );
        assert_eq!(
            main_model_custom_endpoint_code("custom:mine".into(), "".into()),
            1
        );
        assert_eq!(
            main_model_custom_endpoint_code("openai-api".into(), "".into()),
            0
        );
        assert_eq!(
            main_model_custom_endpoint_code(
                "openai-api".into(),
                "https://api.openai.com/v1///".into()
            ),
            0
        );
        assert_eq!(
            main_model_custom_endpoint_code(
                "openai-api".into(),
                "https://api.openai.com/v1?x=1".into()
            ),
            1
        );
        assert_eq!(
            main_model_custom_endpoint_code("unknown".into(), "https://x".into()),
            1
        );
        assert_eq!(
            main_model_custom_endpoint_code("caf\u{e9}".into(), "".into()),
            -1
        );
        assert_eq!(unnamed_endpoint_provider_code(" Ollama ".into()), 1);
        assert_eq!(unnamed_endpoint_provider_code("openai-api".into()), 0);
        assert_eq!(
            normalise_endpoint_address_plan(" HTTPS://X/V1// ".into()),
            Some("https://x/v1".to_string())
        );
        assert_eq!(normalise_endpoint_address_plan("".into()), Some(String::new()));
        assert_eq!(
            reviewed_standard_endpoint_code(
                " OpenAI-API ".into(),
                "HTTPS://API.OPENAI.COM/V1/".into()
            ),
            1
        );
        assert_eq!(
            reviewed_standard_endpoint_code("openai-api".into(), "https://other".into()),
            0
        );
        assert_eq!(
            reviewed_standard_endpoint_code("unknown".into(), "https://x".into()),
            2
        );
    }
}
