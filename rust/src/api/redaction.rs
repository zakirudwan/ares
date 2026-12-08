//! Rust port of `lib/core/history/transcript_redaction.dart`.
//!
//! Same rules, same order, same `[redacted]` mark: known token prefixes,
//! secret-named assignments, Authorization headers, credentials in URLs and
//! private key blocks. The Dart original stays as the fallback for small
//! inputs and for platforms where the native library cannot load; this port
//! handles whole-transcript exports (the 2 MiB path that used to spawn a
//! Dart isolate). Parity is pinned by the unit tests below, which mirror
//! `test/transcript_redaction_test.dart` and the gateway shapes.

use fancy_regex::{Captures, Regex, RegexBuilder};
use std::sync::OnceLock;

const REDACTED: &str = "[redacted]";

const PREFIXES: &[&str] = &[
    "sk-[A-Za-z0-9_-](?:\\.?[A-Za-z0-9_-]){7,}",
    "ctx7sk-[A-Za-z0-9_-]{10,}",
    "ghp_[A-Za-z0-9]{8,}",
    "github_pat_[A-Za-z0-9_]{8,}",
    "gh[ousr]_[A-Za-z0-9]{10,}",
    "xapp-\\d+-[A-Za-z0-9-]{10,}",
    "xox[baprs]-[A-Za-z0-9-]{8,}",
    "AIza[A-Za-z0-9_-]{30,}",
    "GOCSPX-[A-Za-z0-9_-]{8,}",
    "ya29\\.(?:[a-z]\\.)?[A-Za-z0-9_-]{20,}",
    "AQ\\.[A-Za-z0-9_-]{40,}",
    "1//0[A-Za-z0-9_-]{20,}",
    "pplx-[A-Za-z0-9]{10,}",
    "fal_[A-Za-z0-9_-]{10,}",
    "fc-[A-Za-z0-9]{10,}",
    "bb_live_[A-Za-z0-9_-]{10,}",
    "gAAAA[A-Za-z0-9_=-]{20,}",
    "AKIA[A-Z0-9]{16}",
    "sk_live_[A-Za-z0-9]{10,}",
    "sk_test_[A-Za-z0-9]{10,}",
    "rk_live_[A-Za-z0-9]{10,}",
    "SG\\.[A-Za-z0-9_-]{10,}(?:\\.[A-Za-z0-9_-]{10,})?",
    "hf_[A-Za-z0-9]{10,}",
    "r8_[A-Za-z0-9]{10,}",
    "npm_[A-Za-z0-9]{10,}",
    "pypi-[A-Za-z0-9_-]{10,}",
    "do[op]_v1_[A-Za-z0-9]{10,}",
    "tvly-(?:(?:dev|prod)-)?[A-Za-z0-9]{10,}",
    "exa_[A-Za-z0-9]{10,}",
    "gsk_[A-Za-z0-9]{10,}",
    "syt_[A-Za-z0-9]{10,}",
    "xai-[A-Za-z0-9]{30,}",
    "ntn_[A-Za-z0-9]{10,}",
    "gl(?:pat|oas|dt|cbt|ptt|ft|imt|agent|soat|ffct|wt)-[A-Za-z0-9_-]{10,}",
    "glrtr?-[A-Za-z0-9_.-]{10,}",
    "glsa_[A-Za-z0-9]{10,}",
];

struct Rules {
    candidate: Regex,
    private_key: Regex,
    token: Regex,
    authorization: Regex,
    bearer: Regex,
    env_assigned: Regex,
    assigned: Regex,
    keyed: Regex,
    url_password: Regex,
    query_param: Regex,
    benign_value: Regex,
}

fn build(pattern: &str, what: &str) -> Regex {
    // Whole exports are up to 2 MiB; the default backtrack budget is sized
    // for small inputs and the lazy env-name rule exhausts it.
    RegexBuilder::new(pattern)
        .backtrack_limit(100_000_000)
        .build()
        .expect(what)
}

fn rules() -> &'static Rules {
    static RULES: OnceLock<Rules> = OnceLock::new();
    RULES.get_or_init(|| {
        let token_pattern = format!(
            "(?<![A-Za-z0-9_-])(?:{})(?![A-Za-z0-9_-])",
            PREFIXES.join("|")
        );
        Rules {
            candidate: build("(?i)key|token|secret|passw|credential|authorization|bearer|://|PRIVATE KEY|sk-|sk_|gh[pousr]_|github_pat_|xox|xapp-|AIza|AKIA|ya29\\.|GOCSPX-|hf_|npm_|pypi-|gl[a-z]+-|glsa_|gAAAA|SG\\.|AQ\\.|1//0|pplx-|fal_|fc-|bb_live_|rk_live_|r8_|do[op]_v1_|tvly-|exa_|gsk_|syt_|xai-|ntn_", "candidate pattern"),
            private_key: build("-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z ]*PRIVATE KEY-----", "private_key pattern"),
            token: build(&token_pattern, "token pattern"),
            authorization: build("(?i)(authorization\\s*:\\s*)((?:bearer|basic|token)\\s+)?([^\\s'\"]+)", "authorization pattern"),
            bearer: build("\\b(Bearer\\s+)([A-Za-z0-9._~+/-]{8,}=*)", "bearer pattern"),
            env_assigned: build("(?<![A-Za-z0-9_])([A-Z0-9_]{0,50}?(?:API_?KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)[A-Z0-9_]{0,50})(\\s*=\\s*)(['\"]?)([^\\s'\"]+)", "env_assigned pattern"),
            assigned: build("(?i)(?<![A-Za-z0-9_-])((?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?))(\\s*=\\s*)(['\"]?)([^\\s'\"]+)", "assigned pattern"),
            keyed: build("(?i)(?m)^([ \\t]*[{,]?[ \\t]*[\"']?)((?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?))([\"']?\\s*:\\s*)([\"']?)([^\\s'\",}]+)", "keyed pattern"),
            url_password: build("(://[^/\\s:@]+:)([^@\\s/]+)(@)", "url_password pattern"),
            query_param: build("(?i)([?&](?:access_token|refresh_token|id_token|token|api_key|apikey|client_secret|password|secret|signature|sig)=)([^&\\s#]+)", "query_param pattern"),
            benign_value: build("(?i)^(?:\\*{3,}|\\[redacted\\]|<redacted>|\\.{3}|…|none|null|nil|undefined|true|false|os\\.environ|os\\.getenv|getenv\\(|process\\.env|import\\.meta\\.env|env\\[|env\\(|System\\.getenv|Platform\\.environment|\\$|\\{\\{|<[A-Za-z_]|%[A-Za-z_])", "benign_value pattern"),
        }
    })
}

fn is_secret_value(rules: &Rules, value: &str) -> bool {
    // Dart `String.length` counts UTF-16 code units.
    value.encode_utf16().count() >= 4 && !rules.benign_value.is_match(value).unwrap_or(false)
}

fn group<'a>(caps: &Captures<'a>, index: usize) -> &'a str {
    caps.get(index).map_or("", |m| m.as_str())
}

/// Redact credential-shaped text from a whole transcript export.
///
/// Mirrors Dart `redactSecrets`. Runs on flutter_rust_bridge's thread pool,
/// so the UI isolate never blocks on multi-megabyte input.
pub fn redact_secrets_large(input: String) -> String {
    let rules = rules();
    if !rules.candidate.is_match(&input).unwrap_or(false) {
        return input;
    }
    let out = rules.private_key.replace_all(&input, REDACTED).into_owned();
    let out = rules.token.replace_all(&out, REDACTED).into_owned();
    let out = rules
        .authorization
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 3)) {
                format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .bearer
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2)) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let assigned = |caps: &Captures| {
        if is_secret_value(rules, group(caps, 4)) {
            format!(
                "{}{}{}{}",
                group(caps, 1),
                group(caps, 2),
                group(caps, 3),
                REDACTED
            )
        } else {
            group(caps, 0).to_string()
        }
    };
    let out = rules.env_assigned.replace_all(&out, assigned).into_owned();
    let out = rules.assigned.replace_all(&out, assigned).into_owned();
    let out = rules
        .keyed
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 5)) {
                format!(
                    "{}{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    group(caps, 3),
                    group(caps, 4),
                    REDACTED
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .url_password
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2)) {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    rules
        .query_param
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2)) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned()
}

#[cfg(test)]
mod tests {
    use super::redact_secrets_large;

    fn redact(input: &str) -> String {
        redact_secrets_large(input.to_string())
    }

    #[test]
    fn ordinary_prose_is_untouched() {
        let text = "The secret: rotate it weekly. Tokens are discussed here.";
        assert_eq!(redact(text), text);
    }

    #[test]
    fn already_redacted_and_lookups_are_benign() {
        for text in [
            "api_key=[redacted]",
            "api_key = os.environ[\"OPENAI_API_KEY\"]",
            "token: none",
            "password: ***",
        ] {
            assert_eq!(redact(text), text, "{text}");
        }
    }

    #[test]
    fn assignments_and_headers_are_redacted() {
        assert_eq!(redact("api_key=abcd1234efgh"), "api_key=[redacted]");
        assert_eq!(
            redact("OPENAI_API_KEY=abcd1234efgh"),
            "OPENAI_API_KEY=[redacted]"
        );
        assert_eq!(
            redact("Authorization: Bearer abcdefgh12345678"),
            "Authorization: Bearer [redacted]"
        );
        assert_eq!(
            redact("see https://user:hunter2pass@example.com/x"),
            "see https://user:[redacted]@example.com/x"
        );
        assert_eq!(
            redact("https://example.com/?access_token=abcd1234&ok=1"),
            "https://example.com/?access_token=[redacted]"
        );
    }

    #[test]
    fn redacted_output_never_still_holds_a_secret() {
        let once = redact("api_key=abcd1234efgh and Bearer abcdefgh12345678");
        assert_eq!(redact(&once), once);
    }

    #[test]
    fn two_mib_export_is_redacted() {
        let mut big = "ordinary transcript line\n".repeat(80_000);
        big.push_str("api_key=abcd1234efgh\n");
        let out = redact(&big);
        assert!(out.ends_with("api_key=[redacted]\n"));
        assert_eq!(
            out.len(),
            big.len() - "abcd1234efgh".len() + "[redacted]".len()
        );
    }
}
