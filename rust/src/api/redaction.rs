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
    "ASIA[A-Z0-9]{16}",
    "whsec_[A-Za-z0-9]{10,}",
    "sbp_[A-Za-z0-9]{10,}",
    "xoxe-[A-Za-z0-9-]{10,}",
    "eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}",
];

struct Rules {
    candidate: Regex,
    private_key: Regex,
    token: Regex,
    authorization: Regex,
    bearer: Regex,
    basic: Regex,
    scheme_standalone: Regex,
    sensitive_header: Regex,
    cookie_header: Regex,
    authorization_digest: Regex,
    authorization_unknown: Regex,
    keyed_inline: Regex,
    quoted_assigned: Regex,
    url_token: Regex,
    query_long_param: Regex,
    env_assigned: Regex,
    assigned: Regex,
    keyed: Regex,
    url_password: Regex,
    aws_params: Regex,
    keyed_mid_line: Regex,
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
            candidate: build(r#"(?i)key|token|secret|passw|pass|otp|pin|cvc|cvv|card|signature|code|credential|authorization|bearer|basic|cookie|x-api|pwd|auth|session|jwt|session[_-]?id|sessionId|sig|passphrase|://|PRIVATE KEY|sk-|sk_|gh[pousr]_|github_pat_|xox|xapp-|AIza|AKIA|ASIA|ya29\.|GOCSPX-|hf_|npm_|pypi-|gl[a-z]+-|glsa_|gAAAA|SG\.|AQ\.|1//0|pplx-|fal_|fc-|bb_live_|rk_live_|r8_|do[op]_v1_|tvly-|exa_|gsk_|syt_|xai-|ntn_|eyj|whsec_|sbp_"#, "candidate pattern"),
            private_key: build(r#"-----BEGIN[\s\x00-\x1F\x7F-\x9F]*(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY-----[\s\S]*?(?:-----END[\s\x00-\x1F\x7F-\x9F]*(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY-----|$)"#, "private_key pattern"),
            token: build(&token_pattern, "token pattern"),
            authorization: build(r#"(?i)((?:["']?authorization["']?\s*:\s*["']?\s*))((?:bearer|basic|token|apikey|api-key)(?:\s+|\s*[:=]\s*))?["']?\s*([^\s'"]+)(?![A-Za-z0-9._~+/-])(?![ ]+(?:\[redacted\]|[A-Za-z0-9._~+/-]{16,}))"#, "authorization pattern"),
            bearer: build(r#"(?i)\b(Bearer(?:\s*[:=]\s*|\s+|["']\s*))(["']?)([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)\2"#, "bearer pattern"),
            basic: build(r#"(?i)\b(basic(?:\s*[:=]\s*|\s+|["']\s*))(["']?)([A-Za-z0-9+/]{4,}={0,2})\2"#, "basic pattern"),
            scheme_standalone: build(r#"(?i)\b((?:token|apikey|api-key)(?:\s*[:=]\s*|\s+|["']\s*))(["']?)([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)\2"#, "scheme_standalone pattern"),
            sensitive_header: build(r#"(?i)\b(x-api-key|x-auth-token|api-key|apikey|proxy-authorization|x-[a-z-]*auth[a-z-]*)(\s*:\s*["']?\s*)(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'"]+))"#, "sensitive_header pattern"),
            cookie_header: build("(?i)\\b(cookie|set-cookie)(\\s*:\\s*)([^\\n]*=[^\\n]*)", "cookie_header pattern"),
            authorization_digest: build(r#"(?i)((?:["']?authorization["']?\s*:\s*["']?\s*digest(?:\s+|\s*[:=]\s*)))([^\n]+)"#, "authorization_digest pattern"),
            authorization_unknown: build(r#"(?i)(authorization\s*:\s*["']?\s*)((?!(?:bearer|basic|token|apikey|api-key|digest)\s)[A-Za-z][A-Za-z_-]{1,15}\s+)([A-Za-z0-9._~+/-]{4,}={0,2})"#, "authorization_unknown pattern"),
            keyed_inline: build(r#"(?i)([{,]\s*["'])((?:(?:secret|access|private|signing|encryption)[_-]key|token[_-]value|secret[_-]value|pwd|passphrase|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api)Key|auth|session|jwt|session[_-]?id|sessionId|(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|cvc|cvv|card[_-]?number|cardNumber|signature|(?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?)))(["']\s*:\s*)(?:(["'])((?:(?!\4).)+)\4|(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'",}&;]+)))"#, "keyed_inline pattern"),
            quoted_assigned: build(r#"(?i)(?<![A-Za-z0-9_-])((?:(?:secret|access|private|signing|encryption)[_-]key|token[_-]value|secret[_-]value|pwd|passphrase|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api)Key|auth|session|jwt|session[_-]?id|sessionId|(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|cvc|cvv|card[_-]?number|cardNumber|signature|(?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?)))(\s*=\s*)(["'])((?:(?!\3).)+)\3"#, "quoted_assigned pattern"),
            url_token: build("(://)([A-Za-z0-9._~+/-]{16,})(@)", "url_token pattern"),
            query_long_param: build("(?i)([?&](?:key|code)=)([A-Za-z0-9._~+/-]{16,})", "query_long_param pattern"),
            env_assigned: build(r#"(?<![A-Za-z0-9_])([A-Z0-9_]{0,50}?(?:API_?KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)[A-Z0-9_]{0,50})(\s*=\s*)(['"]?)(?:((?i:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'"]+))"#, "env_assigned pattern"),
            assigned: build(r#"(?i)(?<![A-Za-z0-9_-])((?:(?:secret|access|private|signing|encryption)[_-]key|token[_-]value|secret[_-]value|pwd|passphrase|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api)Key|auth|session|jwt|session[_-]?id|sessionId|(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|cvc|cvv|card[_-]?number|cardNumber|signature|(?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?)))(\s*=\s*)(['"]?)(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'"]+))"#, "assigned pattern"),
            keyed: build(r#"(?i)(?m)^([ \t]*[-{,]?[ \t]*["']?)((?:(?:secret|access|private|signing|encryption)[_-]key|token[_-]value|secret[_-]value|pwd|passphrase|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api)Key|auth|session|jwt|session[_-]?id|sessionId|(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|cvc|cvv|card[_-]?number|cardNumber|signature|(?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?)))(["']?\s*:\s*)(["']?)(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'",}&;]+))"#, "keyed pattern"),
            url_password: build("(://[^/\\s:@]+:)([^@\\s/]+)(@)", "url_password pattern"),
            aws_params: build(r#"(?i)\b(Credential|Signature)=(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^,\s]+))"#, "aws_params pattern"),
            keyed_mid_line: build(r#"(?i)(?<![A-Za-z0-9_-])((?:(?:secret|access|private|signing|encryption)[_-]key|token[_-]value|secret[_-]value|pwd|passphrase|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api)Key|auth|session|jwt|session[_-]?id|sessionId|(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|cvc|cvv|card[_-]?number|cardNumber|signature|(?:[a-z0-9]+[_-])*(?:api[_-]?key|token|secret|password|passwd|credentials?)))(\s*:\s*)(["']?)(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^\s'",}&;]+))"#, "keyed_mid_line pattern"),
            query_param: build(r#"(?i)([?&](?:access_token|refresh_token|id_token|token|api_key|apikey|api-key|access-token|refresh-token|id-token|auth|session|jwt|session[_-]?id|sessionId|client_secret|password|secret|signature|sig)=)(?:((?:bearer|basic|token|apikey|api-key)[:=]?)([ \t]+)([^\s'",}&;]+)|([^&\s#]+))"#, "query_param pattern"),
            benign_value: build(r#"(?i)^(?:(?:\*{3,}|\[redacted\]|<redacted>|\.{3}|…|(?:none|null|nil|undefined|true|false)|\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}|\{\{[A-Z_][A-Z0-9_.]*\}\}|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%|(?:bearer|basic|token|apikey|api-key)\s+(?:\*{3,}|\[redacted\]|<redacted>|\$[A-Z_][A-Z0-9_]*))[,;.)\]}]*$|(?:os\.environ|os\.getenv|getenv|process\.env|import\.meta\.env|System\.getenv|Platform\.environment|env)(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|\([^)]*\)?)?[,;.)\]}]*$)"#, "benign_value pattern"),
        }
    })
}

fn is_secret_value(rules: &Rules, value: &str) -> bool {
    if value.encode_utf16().count() < 4 {
        return false;
    }
    // $S3cr3t... is a secret wearing a $VAR costume (Dart parity).
    if value.starts_with(['$', '<', '{'])
        && value.chars().any(|c| c.is_ascii_lowercase())
        && value.chars().any(|c| c.is_ascii_digit())
        && !value.contains('_')
    {
        return true;
    }
    !rules.benign_value.is_match(value).unwrap_or(false)
}

/// Scheme-headed value: redact the tail as part of the same span,
/// however short, unless the tail itself is a benign form.
fn scheme_tail(rules: &Rules, caps: &Captures, prefix: String, scheme_group: usize) -> String {
    let tail = group(caps, scheme_group + 2);
    if is_secret_value(rules, tail) {
        format!(
            "{}{}{}{}",
            prefix,
            group(caps, scheme_group),
            group(caps, scheme_group + 1),
            REDACTED
        )
    } else {
        group(caps, 0).to_string()
    }
}

fn group<'a>(caps: &Captures<'a>, index: usize) -> &'a str {
    caps.get(index).map_or("", |m| m.as_str())
}

// --- Normalisation scanner (port of Dart normalizeRedactionInput) ---
//
// One pass, bounded tail buffer, O(1) assignment state: invisibles
// are decided by left context (credential quote -> drop, secret
// assignment value -> join scheme+tail, scheme/Authorization:/
// private-key word -> space, secret-shape adjacency -> drop,
// otherwise preserved so benign NBSP prose and emoji variation
// selectors survive), and backslash/percent escapes decode in the
// same pass including invisibles between introducer and code and
// repeated encoding. Residual bounds match the Dart original.

fn is_invisible(r: u32) -> bool {
    r <= 0x1F
        || (0x7F..=0x9F).contains(&r)
        || r == 0xA0
        || r == 0xAD
        || r == 0x34F
        || r == 0x61C
        || r == 0x115F
        || r == 0x1160
        || r == 0x1680
        || (0x17B4..=0x17B5).contains(&r)
        || (0x180B..=0x180F).contains(&r)
        || (0x2000..=0x200F).contains(&r)
        || (0x2028..=0x202E).contains(&r)
        || r == 0x202F
        || r == 0x205F
        || (0x2060..=0x206F).contains(&r)
        || r == 0x2800
        || r == 0x3000
        || r == 0x3164
        || (0xFE00..=0xFE0F).contains(&r)
        || r == 0xFEFF
        || r == 0xFFA0
        || r == 0xFFF0
        || (0xFFF9..=0xFFFB).contains(&r)
        || r == 0xE0001
        || (0xE0020..=0xE007F).contains(&r)
        || (0xE0100..=0xE01EF).contains(&r)
        || (0x1BCA0..=0x1BCA3).contains(&r)
        || (0x1D173..=0x1D17A).contains(&r)
}

fn is_word_rune(r: u32) -> bool {
    (0x30..=0x39).contains(&r)
        || (0x41..=0x5A).contains(&r)
        || (0x61..=0x7A).contains(&r)
        || r == 0x5F
        || r == 0x2D
}

fn hex_value(r: u32) -> Option<u32> {
    match r {
        0x30..=0x39 => Some(r - 0x30),
        0x41..=0x46 => Some(r - 0x41 + 10),
        0x61..=0x66 => Some(r - 0x61 + 10),
        _ => None,
    }
}

fn is_escapable(r: u32) -> bool {
    matches!(r, 0x22 | 0x27 | 0x5F | 0x3D | 0x3A | 0x2D | 0x2F | 0x20)
}

fn is_secret_assignment_name(word: &str) -> bool {
    if word.is_empty() {
        return false;
    }
    let w = word.to_lowercase();
    const EXACT: &[&str] = &[
        "api_key",
        "api-key",
        "apikey",
        "x-api-key",
        "x-auth-token",
        "token",
        "secret",
        "password",
        "passwd",
        "pass",
        "passphrase",
        "pwd",
        "credential",
        "credentials",
        "auth",
        "session",
        "jwt",
        "otp",
        "pin",
        "cvc",
        "cvv",
        "cookie",
        "set-cookie",
        "signature",
        "client_secret",
        "access_token",
        "refresh_token",
        "id_token",
        "auth_token",
        "session_id",
        "sessionid",
        "private_key",
        "secret_key",
        "access_key",
        "signing_key",
        "encryption_key",
        "card_number",
        "cardnumber",
    ];
    if EXACT.contains(&w.as_str()) {
        return true;
    }
    const SUFFIXES: &[&str] = &[
        "_api_key",
        "-api-key",
        "_apikey",
        "_token",
        "-token",
        "_secret",
        "-secret",
        "_password",
        "_passwd",
        "_credential",
        "_credentials",
        "_key",
        "-key",
        "_pass",
        "-pass",
    ];
    if SUFFIXES.iter().any(|s| w.ends_with(s)) {
        return true;
    }
    if word == word.to_uppercase()
        && [
            "api_key",
            "apikey",
            "token",
            "secret",
            "password",
            "passwd",
            "credential",
        ]
        .iter()
        .any(|n| w.contains(n))
    {
        return true;
    }
    word.chars().any(|c| c.is_ascii_uppercase())
        && (w.ends_with("secret")
            || w.ends_with("token")
            || w.ends_with("password")
            || w.ends_with("passphrase")
            || w.ends_with("key")
            || w == "sessionid"
            || w == "cardnumber")
}

fn is_strong_colon_name(word: &str) -> bool {
    let w = word.to_lowercase();
    const EXACT: &[&str] = &[
        "api_key",
        "api-key",
        "apikey",
        "x-api-key",
        "x-auth-token",
        "password",
        "passwd",
        "passphrase",
        "pwd",
        "token",
        "credential",
        "credentials",
        "client_secret",
        "access_token",
        "refresh_token",
        "private_key",
        "secret_key",
        "access_key",
        "signing_key",
        "encryption_key",
        "session_id",
        "sessionid",
        "jwt",
        "otp",
        "pin",
        "cvc",
        "cvv",
        "card_number",
        "cardnumber",
    ];
    if EXACT.contains(&w.as_str()) {
        return true;
    }
    const SUFFIXES: &[&str] = &[
        "_api_key",
        "-api-key",
        "_apikey",
        "_token",
        "-token",
        "_password",
        "_passwd",
        "_credential",
        "_credentials",
    ];
    SUFFIXES.iter().any(|s| w.ends_with(s))
}

struct Normalizer {
    runes: Vec<u32>,
    out: Vec<u32>,
    i: usize,
    current_word: String,
    word_before_separator: String,
    value_pending: bool,
    in_secret_value: bool,
    value_quote: Option<u32>,
}

impl Normalizer {
    fn tail(&self) -> String {
        let start = self.out.len().saturating_sub(64);
        self.out[start..]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect()
    }

    fn emit(&mut self, r: u32) {
        if self.in_secret_value {
            if let Some(q) = self.value_quote {
                if r == q {
                    self.in_secret_value = false;
                    self.value_quote = None;
                }
            } else if matches!(
                r,
                0x20 | 0x09 | 0x0A | 0x0D | 0x2C | 0x3B | 0x7D | 0x5D | 0x29
            ) {
                self.in_secret_value = false;
            }
        } else if self.value_pending {
            if r == 0x20 || r == 0x09 {
                // Still waiting for the value.
            } else if r == 0x22 || r == 0x27 {
                self.in_secret_value = true;
                self.value_quote = Some(r);
                self.value_pending = false;
            } else if matches!(r, 0x2C | 0x3B | 0x7D | 0x5D | 0x29 | 0x0A) {
                self.value_pending = false;
            } else {
                self.in_secret_value = true;
                self.value_quote = None;
                self.value_pending = false;
            }
        } else if (r == 0x3D || r == 0x3A)
            && is_secret_assignment_name(&self.current_word)
            && (r == 0x3D || is_strong_colon_name(&self.current_word))
        {
            self.value_pending = true;
        }
        if r == 0x3D || r == 0x3A {
            self.word_before_separator = self.current_word.clone();
        }
        self.out.push(r);
        if is_word_rune(r) {
            if let Some(c) = char::from_u32(r) {
                self.current_word.push(c);
            }
            if self.current_word.len() > 64 {
                let cut = self.current_word.len() - 64;
                self.current_word.drain(..cut);
            }
        } else {
            self.current_word.clear();
        }
    }

    fn needs_space_tail(&self) -> bool {
        let tail = self.tail();
        let t = tail.trim_end().to_lowercase();
        for word in [
            "bearer", "basic", "token", "apikey", "api-key", "begin", "private", "end",
        ] {
            if let Some(prefix) = t.strip_suffix(word) {
                if prefix.is_empty()
                    || !prefix
                        .chars()
                        .last()
                        .is_some_and(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
                {
                    return true;
                }
            }
        }
        if t.ends_with("-----begin") {
            return true;
        }
        // authorization\s*:
        if let Some(prefix) = t.strip_suffix(':') {
            if prefix.trim_end().ends_with("authorization") {
                return true;
            }
        }
        false
    }

    fn quote_context_tail(&self) -> bool {
        let tail = self.tail();
        let Some(stripped) = tail.strip_suffix(['"', '\'']) else {
            return false;
        };
        let t = stripped.trim_end().to_lowercase();
        if t.ends_with(':') || t.ends_with('=') {
            return true;
        }
        [
            "bearer",
            "basic",
            "token",
            "apikey",
            "api-key",
            "authorization",
        ]
        .iter()
        .any(|word| {
            t.strip_suffix(word).is_some_and(|prefix| {
                prefix.is_empty()
                    || !prefix
                        .chars()
                        .last()
                        .is_some_and(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
            })
        })
    }

    fn skip_invisible(&self, idx: usize) -> usize {
        let mut j = idx;
        while j < self.runes.len() && is_invisible(self.runes[j]) {
            j += 1;
        }
        j
    }

    fn secret_shape_adjacency(&self, next_idx: usize) -> bool {
        let Some(&prev) = self.out.last() else {
            return false;
        };
        let j = self.skip_invisible(next_idx);
        if j >= self.runes.len() {
            return false;
        }
        let next = self.runes[j];
        if (prev == 0x3D || prev == 0x3A) && is_secret_assignment_name(&self.word_before_separator)
        {
            return true;
        }
        if !is_word_rune(prev) {
            return false;
        }
        if next == 0x3D || next == 0x3A {
            return is_secret_assignment_name(&self.current_word);
        }
        if !is_word_rune(next) {
            return false;
        }
        let mut k = j;
        while k < self.runes.len() && is_word_rune(self.runes[k]) {
            k += 1;
        }
        if k >= self.runes.len() || (self.runes[k] != 0x3D && self.runes[k] != 0x3A) {
            return false;
        }
        let next_token: String = self.runes[j..k]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if !next_token.starts_with('_')
            && !next_token.starts_with('-')
            && is_secret_assignment_name(&next_token)
        {
            return false;
        }
        let combined = format!("{}{}", self.current_word, next_token).to_lowercase();
        [
            "key",
            "token",
            "secret",
            "pass",
            "auth",
            "credential",
            "session",
            "jwt",
            "pwd",
            "otp",
            "pin",
            "cvc",
            "cvv",
            "card",
            "private",
            "bearer",
            "basic",
            "cookie",
            "signature",
        ]
        .iter()
        .any(|n| combined.contains(n))
    }

    fn emit_invisible(&mut self, original: u32, next_idx: usize, decoded_space: bool, force: bool) {
        if matches!(original, 0x0A | 0x0D) {
            self.emit(original);
            return;
        }
        if self.in_secret_value || self.value_pending {
            return;
        }
        if self.quote_context_tail() {
            return;
        }
        if self.needs_space_tail() {
            self.emit(0x20);
            return;
        }
        if self.secret_shape_adjacency(next_idx) {
            return;
        }
        if decoded_space {
            self.emit(0x20);
            return;
        }
        let is_control = original <= 0x1F || (0x7F..=0x9F).contains(&original);
        let is_tab_newline = matches!(original, 0x09 | 0x0A | 0x0D);
        if force || (is_control && !is_tab_newline) {
            return;
        }
        self.emit(original);
    }

    fn emit_decoded(&mut self, code: u32, next_idx: usize, from_percent: bool) {
        if matches!(code, 0x20 | 0x09 | 0x0A | 0x0D) {
            self.emit_invisible(0xA0, next_idx, true, false);
            return;
        }
        if is_invisible(code) {
            self.emit_invisible(code, next_idx, false, true);
            return;
        }
        if from_percent && code >= 0x80 {
            self.emit(0x25);
            for unit in format!("{code:02X}").chars() {
                self.emit(unit as u32);
            }
            return;
        }
        self.emit(code);
    }

    fn parse_hex(&self, idx: usize, digits: usize) -> Option<(u32, usize)> {
        let mut value = 0u32;
        let mut j = idx;
        for _ in 0..digits {
            j = self.skip_invisible(j);
            let h = hex_value(*self.runes.get(j)?)?;
            value = value * 16 + h;
            j += 1;
        }
        Some((value, j))
    }

    fn resolve_percent(&self, idx: usize) -> Option<(u32, usize)> {
        let (mut code, mut end) = self.parse_hex(idx + 1, 2)?;
        while code == 0x25 {
            let Some((next_code, next_end)) = self.parse_hex(end, 2) else {
                break;
            };
            code = next_code;
            end = next_end;
        }
        Some((code, end))
    }

    fn parse_chain(&mut self, intro: u32, start: usize) {
        let mut current_intro = intro;
        let mut idx = start;
        loop {
            if current_intro == 0x5C {
                let mut count = 1usize;
                let mut j = idx;
                loop {
                    let k = self.skip_invisible(j);
                    if k < self.runes.len() && self.runes[k] == 0x5C {
                        count += 1;
                        j = k + 1;
                        continue;
                    }
                    j = k;
                    break;
                }
                if j >= self.runes.len() {
                    for _ in 0..count {
                        self.emit(0x5C);
                    }
                    self.i = j;
                    return;
                }
                let f = self.runes[j];
                if f == 0x75 || f == 0x78 {
                    if let Some((code, end)) = self.parse_hex(j + 1, if f == 0x75 { 4 } else { 2 })
                    {
                        if code <= 0xFF {
                            idx = end;
                            if code == 0x5C || code == 0x25 {
                                current_intro = code;
                                continue;
                            }
                            self.emit_decoded(code, idx, false);
                            self.i = idx;
                            return;
                        }
                    }
                }
                if is_escapable(f) {
                    idx = j + 1;
                    if f == 0x20 {
                        self.emit_invisible(0xA0, idx, true, false);
                    } else {
                        self.emit(f);
                    }
                    self.i = idx;
                    return;
                }
                if f == 0x25 {
                    if let Some((code, end)) = self.resolve_percent(j) {
                        if is_escapable(code)
                            || code == 0x20
                            || is_invisible(code)
                            || code == 0x5C
                            || code == 0x25
                        {
                            idx = end;
                            if code == 0x5C || code == 0x25 {
                                current_intro = code;
                                continue;
                            }
                            self.emit_decoded(code, idx, true);
                            self.i = idx;
                            return;
                        }
                    }
                }
                for _ in 0..count {
                    self.emit(0x5C);
                }
                self.i = j;
                return;
            } else {
                let Some((mut code, mut end)) = self.parse_hex(idx, 2) else {
                    self.emit(0x25);
                    self.i = idx;
                    return;
                };
                while code == 0x25 {
                    let Some((next_code, next_end)) = self.parse_hex(end, 2) else {
                        break;
                    };
                    code = next_code;
                    end = next_end;
                }
                idx = end;
                if code == 0x5C {
                    current_intro = 0x5C;
                    continue;
                }
                self.emit_decoded(code, idx, true);
                self.i = idx;
                return;
            }
        }
    }
}

fn normalize_redaction_input(input: &str) -> String {
    let mut normalizer = Normalizer {
        runes: input.chars().map(|c| c as u32).collect(),
        out: Vec::new(),
        i: 0,
        current_word: String::new(),
        word_before_separator: String::new(),
        value_pending: false,
        in_secret_value: false,
        value_quote: None,
    };
    while normalizer.i < normalizer.runes.len() {
        let r = normalizer.runes[normalizer.i];
        if r == 0x5C || r == 0x25 {
            let start = normalizer.i + 1;
            normalizer.parse_chain(r, start);
        } else if is_invisible(r) {
            let next = normalizer.i + 1;
            normalizer.emit_invisible(r, next, false, false);
            normalizer.i += 1;
        } else {
            normalizer.emit(r);
            normalizer.i += 1;
        }
    }
    normalizer
        .out
        .iter()
        .filter_map(|r| char::from_u32(*r))
        .collect()
}

fn token_like(value: &str) -> bool {
    let core = value.trim_end_matches(['.', '_', '~', '+', '/', '-']);
    core.chars()
        .any(|c| c.is_ascii_digit() || "._~+/-".contains(c))
        || core.len() >= 12
}

/// Redact credential-shaped text from a whole transcript export.
///
/// Mirrors Dart `redactSecrets`. Runs on flutter_rust_bridge's thread pool,
/// so the UI isolate never blocks on multi-megabyte input.
pub fn redact_secrets_large(input: String) -> String {
    let rules = rules();
    let encoded_trigger = input.chars().any(|c| {
        c == '%' || c == '\\' || (is_invisible(c as u32) && !matches!(c, '\t' | '\n' | '\r'))
    });
    if !rules.candidate.is_match(&input).unwrap_or(false) && !encoded_trigger {
        return input;
    }
    let normalized = normalize_redaction_input(&input);
    if !rules.candidate.is_match(&normalized).unwrap_or(false) {
        return input;
    }
    let out = rules
        .private_key
        .replace_all(&normalized, REDACTED)
        .into_owned();
    let out = rules.token.replace_all(&out, REDACTED).into_owned();
    let out = rules
        .authorization_digest
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2).trim()) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .authorization_unknown
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 3)) && (group(caps, 3).len() >= 4) {
                format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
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
            let value = group(caps, 3);
            if token_like(value) && is_secret_value(rules, value) {
                format!(
                    "{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    REDACTED,
                    group(caps, 2)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .basic
        .replace_all(&out, |caps: &Captures| {
            let value = group(caps, 3);
            let base64_like = value.len() % 4 != 1
                && (value
                    .chars()
                    .any(|c| c.is_ascii_digit() || "+/=".contains(c))
                    || value.len() >= 16);
            if base64_like && is_secret_value(rules, value) {
                format!(
                    "{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    REDACTED,
                    group(caps, 2)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .scheme_standalone
        .replace_all(&out, |caps: &Captures| {
            let value = group(caps, 3);
            if token_like(value) && is_secret_value(rules, value) {
                format!(
                    "{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    REDACTED,
                    group(caps, 2)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .sensitive_header
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!("{}{}", group(caps, 1), group(caps, 2));
            if caps.get(3).is_some() {
                scheme_tail(rules, caps, prefix, 3)
            } else if is_secret_value(rules, group(caps, 6)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .cookie_header
        .replace_all(&out, |caps: &Captures| {
            format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
        })
        .into_owned();
    let assigned = |caps: &Captures| {
        let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
        if caps.get(4).is_some() {
            scheme_tail(rules, caps, prefix, 4)
        } else if is_secret_value(rules, group(caps, 7)) {
            format!("{}{}", prefix, REDACTED)
        } else {
            group(caps, 0).to_string()
        }
    };
    let out = rules
        .quoted_assigned
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 4)) {
                format!(
                    "{}{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    group(caps, 3),
                    REDACTED,
                    group(caps, 3)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules.env_assigned.replace_all(&out, assigned).into_owned();
    let out = rules.assigned.replace_all(&out, assigned).into_owned();
    let out = rules
        .keyed_inline
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
            if caps.get(6).is_some() {
                scheme_tail(rules, caps, prefix, 6)
            } else {
                let value = if caps.get(5).is_some() {
                    group(caps, 5)
                } else {
                    group(caps, 9)
                };
                let quote = group(caps, 4);
                if is_secret_value(rules, value) {
                    format!("{}{}{}{}", prefix, quote, REDACTED, quote)
                } else {
                    group(caps, 0).to_string()
                }
            }
        })
        .into_owned();
    let out = rules
        .keyed
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!(
                "{}{}{}{}",
                group(caps, 1),
                group(caps, 2),
                group(caps, 3),
                group(caps, 4)
            );
            if caps.get(5).is_some() {
                scheme_tail(rules, caps, prefix, 5)
            } else if is_secret_value(rules, group(caps, 8)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .aws_params
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!("{}=", group(caps, 1));
            if caps.get(2).is_some() {
                scheme_tail(rules, caps, prefix, 2)
            } else if is_secret_value(rules, group(caps, 5)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .keyed_mid_line
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
            if caps.get(4).is_some() {
                return scheme_tail(rules, caps, prefix, 4);
            }
            let value = group(caps, 7);
            let name = group(caps, 1).to_lowercase();
            let strong_key = [
                "api_key",
                "api-key",
                "apikey",
                "private",
                "signing",
                "encryption",
                "access_key",
                "access-key",
                "password",
                "passwd",
                "passphrase",
                "pwd",
                "token",
                "credential",
                "client_secret",
                "client-secret",
                "secret_key",
                "secret-key",
                "session_id",
                "session-id",
                "sessionid",
                "jwt",
                "otp",
                "pin",
                "cvc",
                "cvv",
                "card",
            ]
            .iter()
            .any(|k| name.contains(k));
            let token_like = strong_key || value.chars().any(|c| c.is_ascii_digit());
            if token_like && is_secret_value(rules, value) {
                format!("{}{}", prefix, REDACTED)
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
    let out = rules
        .url_token
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2))
                && group(caps, 2)
                    .chars()
                    .any(|c| c.is_ascii_digit() || c == '-' || c == '_')
            {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .query_param
        .replace_all(&out, |caps: &Captures| {
            if caps.get(2).is_some() {
                scheme_tail(rules, caps, group(caps, 1).to_string(), 2)
            } else if is_secret_value(rules, group(caps, 5)) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    rules
        .query_long_param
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
    fn strengthened_shapes_match_dart() {
        for (input, expected) in [
            (
                "Authorization: Basic dXNlcjpwYXNzd29yZA==",
                "Authorization: Basic [redacted]",
            ),
            ("bearer S3cr3tValue12345", "bearer [redacted]"),
            (
                "{\"a\":1,\"api_key\":\"S3cr3tValue12345\"}",
                "{\"a\":1,\"api_key\":\"[redacted]\"}",
            ),
            (
                "Cookie: session=S3cr3tValue12345; theme=dark",
                "Cookie: [redacted]",
            ),
            ("password=noneOfYourBusiness1", "password=[redacted]"),
            (
                "the bearer certificate is ready",
                "the bearer certificate is ready",
            ),
            ("password=none", "password=none"),
        ] {
            assert_eq!(redact(input), expected, "{input}");
        }
        assert!(
            !redact("Authorization: Digest username=\"u\", response=\"S3cr3tValue12345\"")
                .contains("S3cr3tValue12345")
        );
    }

    #[test]
    fn must_fix_shapes_match_dart() {
        let secret = "S3cr3tValue12345";
        for input in [
            format!("Authorization:\" {secret}"),
            format!("Authorization:\" Token {secret}"),
            format!("Bearer\" {secret}"),
            format!("Bearer:{secret}"),
            format!("Bearer={secret}"),
            "Bearer: abc123".to_string(),
            format!("api_key=Token {secret}"),
            format!("password=ApiKey {secret}"),
            "api_key=Bearer ab12".to_string(),
            "api_key=Basic ab12".to_string(),
            format!("api_key=***{secret}"),
            format!("password=none-{secret}"),
            format!("api_key=os.environ-{secret}"),
            format!("api%5fkey={secret}"),
            format!("Bearer%20{secret}"),
            format!("api%20_key={secret}"),
            format!("Authorization:%22{secret}%22"),
            format!("api%00_key={secret}"),
            format!("Bearer%2520{secret}"),
            format!("api\\x5fkey={secret}"),
            format!("api\\\u{0}_key={secret}"),
            format!("api\u{1680}_key={secret}"),
            format!("Bearer\u{fe0f}{secret}"),
            format!("-----BEGINPRIVATEKEY-----\n{secret}"),
            format!("-----BEGIN\u{0}RSA PRIVATE KEY-----\n{secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(!out.contains("ab12"), "{input} -> {out}");
            assert!(!out.contains("abc123"), "{input} -> {out}");
        }
        for text in [
            "api_key=***",
            "api_key=[redacted]",
            "password=none",
            "api_key=Bearer ***",
            "api_key=Token [redacted]",
            "hello%20world",
            "the secret\u{a0}plan is ready",
            "Set the password in Settings, then pick a token budget.",
        ] {
            assert_eq!(redact(text), text, "{text}");
        }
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
