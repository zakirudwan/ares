//! AI search query rewrite decisions.
//!
//! Dart keeps HTTP, credentials, JSON request encoding, exceptions
//! and the original logic as fallback. Only the status decision,
//! base-url join and response extraction move.

fn trim_declines(s: &str) -> bool {
    // Dart trim removes some code points Rust char::is_whitespace
    // does not (and vice versa at the edges); decline so Dart keeps
    // exact Unicode trim semantics.
    s.chars().any(|c| !c.is_ascii() && (c.is_whitespace() || c == '\u{feff}'))
}

/// HTTP status decision: 0 parse body, 1 auth rejected,
/// 2 degrade to the original query, 3 other HTTP error.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_search_status_code(status: i32) -> i32 {
    match status {
        200 => 0,
        401 | 403 => 1,
        404 | 429 => 2,
        // Redirects are never followed (NoGatewayRedirects); a 3xx is a
        // proxy/host misroute, so degrade to the original query like 404.
        300..=399 => 2,
        s if s >= 500 => 2,
        _ => 3,
    }
}

/// Join base url and path prefix exactly as Dart: strip one
/// trailing slash from the base, trim the prefix, strip its
/// leading/trailing slashes. None declines to Dart fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_search_join_base_url(base_url: String, prefix: String) -> Option<String> {
    if trim_declines(&prefix) {
        return None;
    }
    let base = base_url.strip_suffix('/').unwrap_or(&base_url);
    let clean = prefix.trim().trim_matches('/');
    if clean.is_empty() {
        Some(base.to_string())
    } else {
        Some(format!("{base}/{clean}"))
    }
}

/// Error message extraction plan: empty vec means no message,
/// one empty string declines to Dart fallback, otherwise the
/// single element is the trimmed message.
#[flutter_rust_bridge::frb(sync)]
pub fn ai_search_error_message_plan(body: String) -> Vec<String> {
    let Ok(decoded) = serde_json::from_str::<serde_json::Value>(&body) else {
        return Vec::new();
    };
    let Some(error) = decoded.get("error").filter(|e| e.is_object()) else {
        return Vec::new();
    };
    match error.get("message") {
        None | Some(serde_json::Value::Null) => Vec::new(),
        Some(serde_json::Value::String(message)) => {
            if trim_declines(message) {
                return vec![String::new()];
            }
            let trimmed = message.trim();
            if trimmed.is_empty() {
                Vec::new()
            } else {
                vec![trimmed.to_string()]
            }
        }
        // Dart would toString() a non-string message; its exact
        // formatting stays Dart's job.
        Some(_) => vec![String::new()],
    }
}

/// Rewritten query extraction plan: ["malformed"], ["empty"],
/// ["decline"], or ["ok", query].
#[flutter_rust_bridge::frb(sync)]
pub fn ai_search_rewritten_query_plan(body: String) -> Vec<String> {
    let Ok(decoded) = serde_json::from_str::<serde_json::Value>(&body) else {
        return vec!["malformed".to_string()];
    };
    if !decoded.is_object() {
        return vec!["malformed".to_string()];
    }
    match decoded.get("query") {
        None | Some(serde_json::Value::Null) => vec!["empty".to_string()],
        Some(serde_json::Value::String(query)) => {
            if trim_declines(query) {
                return vec!["decline".to_string()];
            }
            let trimmed = query.trim();
            if trimmed.is_empty() {
                vec!["empty".to_string()]
            } else {
                vec!["ok".to_string(), trimmed.to_string()]
            }
        }
        Some(_) => vec!["decline".to_string()],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decisions() {
        assert_eq!(ai_search_status_code(200), 0);
        assert_eq!(ai_search_status_code(401), 1);
        assert_eq!(ai_search_status_code(403), 1);
        assert_eq!(ai_search_status_code(404), 2);
        assert_eq!(ai_search_status_code(429), 2);
        assert_eq!(ai_search_status_code(302), 2);
        assert_eq!(ai_search_status_code(307), 2);
        assert_eq!(ai_search_status_code(399), 2);
        assert_eq!(ai_search_status_code(503), 2);
        assert_eq!(ai_search_status_code(400), 3);
        assert_eq!(
            ai_search_join_base_url("http://h:8642/".into(), "".into()).as_deref(),
            Some("http://h:8642")
        );
        assert_eq!(
            ai_search_join_base_url("http://h//".into(), " /api/ ".into()).as_deref(),
            Some("http://h//api")
        );
        assert_eq!(
            ai_search_join_base_url("http://h".into(), "///".into()).as_deref(),
            Some("http://h")
        );
        assert_eq!(
            ai_search_error_message_plan(r#"{"error":{"message":" nope "}}"#.into()),
            vec!["nope"]
        );
        assert!(ai_search_error_message_plan("{}".into()).is_empty());
        assert!(ai_search_error_message_plan("not json".into()).is_empty());
        assert_eq!(
            ai_search_error_message_plan(r#"{"error":{"message":42}}"#.into()),
            vec![""]
        );
        assert_eq!(
            ai_search_rewritten_query_plan(r#"{"query":" C-MAY "}"#.into()),
            vec!["ok", "C-MAY"]
        );
        assert_eq!(
            ai_search_rewritten_query_plan(r#"{"query":"  "}"#.into()),
            vec!["empty"]
        );
        assert_eq!(
            ai_search_rewritten_query_plan("[1]".into()),
            vec!["malformed"]
        );
        assert_eq!(
            ai_search_rewritten_query_plan(r#"{"query":42}"#.into()),
            vec!["decline"]
        );
    }
}
