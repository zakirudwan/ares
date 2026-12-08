//! Response receipt and final-evidence plans for conversation projection.
//!
//! Row maps and Dart originals stay in Dart. Codes: 1 yes, 0 no,
//! -1 decline so Dart keeps its Unicode trim and lowercase semantics.

#[allow(dead_code)]
fn ascii_trimmed_non_empty(value: &str) -> bool {
    value
        .bytes()
        .any(|b| !matches!(b, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r'))
}

#[allow(dead_code, clippy::too_many_arguments)]
fn receipt(
    partial: bool,
    failed: bool,
    completed_code: i32,
    success_code: i32,
    error_present: bool,
    error_text: &str,
    status_present: bool,
    status: &str,
    finish_present: bool,
    finish_is_string: bool,
    finish: &str,
) -> Option<bool> {
    if !error_text.is_ascii() || !status.is_ascii() || !finish.is_ascii() {
        return None;
    }
    if partial
        || failed
        || completed_code == 0
        || success_code == 0
        || (error_present && ascii_trimmed_non_empty(error_text))
    {
        return Some(false);
    }
    if status_present
        && !matches!(
            status.to_ascii_lowercase().as_str(),
            "completed" | "complete" | "done" | "success" | "succeeded"
        )
    {
        return Some(false);
    }
    Some(
        !finish_present
            || (finish_is_string && matches!(finish, "stop" | "end_turn")),
    )
}

/// Successful response receipt: 1 yes, 0 no, -1 decline non-ASCII text.
/// completed_code and success_code: 1 true, 0 false, -1 absent or other.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn successful_receipt_code(
    partial: bool,
    failed: bool,
    completed_code: i32,
    success_code: i32,
    error_present: bool,
    error_text: String,
    status_present: bool,
    status: String,
    finish_present: bool,
    finish_is_string: bool,
    finish: String,
) -> i32 {
    match receipt(
        partial,
        failed,
        completed_code,
        success_code,
        error_present,
        &error_text,
        status_present,
        &status,
        finish_present,
        finish_is_string,
        &finish,
    ) {
        Some(true) => 1,
        Some(false) => 0,
        None => -1,
    }
}

/// Final response evidence: 1 yes, 0 no, -1 decline non-ASCII text.
/// chat_response_complete_code: 1 true, 0 false, -1 absent or other.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn final_evidence_code(
    partial: bool,
    failed: bool,
    completed_code: i32,
    success_code: i32,
    error_present: bool,
    error_text: String,
    status_present: bool,
    status: String,
    finish_present: bool,
    finish_is_string: bool,
    finish: String,
    chat_response_complete_code: i32,
    received: bool,
) -> i32 {
    let ok = receipt(
        partial,
        failed,
        completed_code,
        success_code,
        error_present,
        &error_text,
        status_present,
        &status,
        finish_present,
        finish_is_string,
        &finish,
    );
    match ok {
        None => -1,
        Some(false) => 0,
        Some(true) => {
            if chat_response_complete_code == 1 {
                1
            } else if received {
                0
            } else if completed_code == 1
                || success_code == 1
                || status_present
                || (finish_is_string && matches!(finish.as_str(), "stop" | "end_turn"))
            {
                1
            } else {
                0
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn code(status: &str, finish: &str) -> i32 {
        successful_receipt_code(
            false,
            false,
            -1,
            -1,
            false,
            String::new(),
            !status.is_empty(),
            status.to_string(),
            !finish.is_empty(),
            true,
            finish.to_string(),
        )
    }

    #[test]
    fn receipt_rules() {
        assert_eq!(code("", ""), 1);
        assert_eq!(code("DONE", "stop"), 1);
        assert_eq!(code("running", ""), 0);
        assert_eq!(code("", "tool_calls"), 0);
        assert_eq!(code("done\u{e9}", ""), -1);
        // Error text that trims away does not block; real text does.
        assert_eq!(
            successful_receipt_code(
                false,
                false,
                -1,
                -1,
                true,
                "  \t".into(),
                false,
                String::new(),
                false,
                false,
                String::new(),
            ),
            1
        );
        assert_eq!(
            successful_receipt_code(
                false,
                false,
                -1,
                -1,
                true,
                "boom".into(),
                false,
                String::new(),
                false,
                false,
                String::new(),
            ),
            0
        );
    }

    #[test]
    fn evidence_rules() {
        let ev = |crc: i32, received: bool, completed: i32| {
            final_evidence_code(
                false,
                false,
                completed,
                -1,
                false,
                String::new(),
                false,
                String::new(),
                false,
                false,
                String::new(),
                crc,
                received,
            )
        };
        assert_eq!(ev(1, true, -1), 1);
        assert_eq!(ev(-1, true, 1), 0);
        assert_eq!(ev(-1, false, 1), 1);
        assert_eq!(ev(-1, false, -1), 0);
    }
}
