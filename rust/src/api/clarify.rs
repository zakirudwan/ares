//! Gateway clarify request identity and choice plans.
//!
//! Payload maps and Dart originals stay in Dart as fallback.

/// First non-empty trimmed of prompt, request, id.
/// Empty string when none. None decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn clarify_request_id_plan(prompt: String, request: String, id: String) -> Option<String> {
    if !prompt.is_ascii() || !request.is_ascii() || !id.is_ascii() {
        return None;
    }
    for v in [prompt, request, id] {
        let t = v.trim();
        if !t.is_empty() {
            return Some(t.to_string());
        }
    }
    Some(String::new())
}

/// Kept choice indexes: trimmed non-empty, length at most 200,
/// no newline or carriage return. Decline [-1] on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn clarify_choices_plan(choices: Vec<String>) -> Vec<i32> {
    if choices.iter().any(|c| !c.is_ascii()) {
        return vec![-1];
    }
    choices
        .iter()
        .enumerate()
        .filter(|(_, c)| {
            !c.trim().is_empty() && c.len() <= 200 && !c.contains('\n') && !c.contains('\r')
        })
        .map(|(i, _)| i as i32)
        .collect()
}

/// Identity key: request alone, or request, colons, question.
/// Empty question means null. None decline on non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn clarify_identity_key_plan(request: String, question: String, has_question: bool) -> Option<String> {
    if !request.is_ascii() || !question.is_ascii() {
        return None;
    }
    if !has_question {
        Some(request)
    } else {
        Some(format!("{request}::{question}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clarify_matches_dart() {
        assert_eq!(
            clarify_request_id_plan(" p ".into(), "r".into(), "i".into()).unwrap(),
            "p"
        );
        assert_eq!(
            clarify_request_id_plan(" ".into(), "".into(), " i ".into()).unwrap(),
            "i"
        );
        assert_eq!(
            clarify_request_id_plan("".into(), "".into(), "".into()).unwrap(),
            ""
        );
        assert!(clarify_request_id_plan("pé".into(), "".into(), "".into()).is_none());
        assert_eq!(
            clarify_choices_plan(vec![
                "a".into(),
                " ".into(),
                "b\nc".into(),
                "x".repeat(201),
                "ok".into()
            ]),
            vec![0, 4]
        );
        assert_eq!(clarify_choices_plan(vec!["pé".into()]), vec![-1]);
        assert_eq!(
            clarify_identity_key_plan("r".into(), "".into(), false).unwrap(),
            "r"
        );
        assert_eq!(
            clarify_identity_key_plan("r".into(), "q".into(), true).unwrap(),
            "r::q"
        );
    }
}
