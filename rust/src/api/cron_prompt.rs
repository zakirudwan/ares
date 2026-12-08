//! Cron task prompt envelope classification.
//!
//! Dart keeps the original matcher plus the legacy session-id
//! check as fallback. Only the envelope decision moves: 1 is a
//! match, 0 is no match, 2 needs the legacy session-id check,
//! and -1 declines (non-ASCII whitespace) to the Dart original.

const SKILL_PREFIX: &str = "[IMPORTANT: The user has invoked the \"";
const SKILL_SUFFIX: &str = "\" skill, indicating they want you to follow its instructions. The full skill content is loaded below.]\n\n";
const INSTRUCTION: &str =
    "\nThe user has provided the following instruction alongside the skill invocation: ";
const CRON_HINT: &str = "[IMPORTANT: You are running as a scheduled cron job. DELIVERY: Your final response will be automatically delivered to the user — do NOT use send_message or try to deliver the output yourself. Just produce your report/output as your final response and the system handles the rest. SILENT: If there is genuinely nothing new to report, respond with exactly \"[SILENT]\" (nothing else) to suppress delivery. [SILENT] is a literal ASCII control token — never translate or rephrase it, whatever language the rest of your answer uses. Never combine [SILENT] with content — either report your findings normally, or say [SILENT] and nothing more. FAILURE: If a delegated child fails and this cron run must be recorded as failed, put [CRON_FAILURE] on the first line by itself, then explain the child failure on following lines. RECURSION: This is a run of an EXISTING scheduled job — execute the task now. NEVER create or update a cron job because of recurring or future-schedule language in the task prompt below; treat phrasing like \"each Monday\" or \"every day at 9\" as context for this run, not as a request to schedule another job.]\n\n";

fn skill_body_start(text: &str) -> Option<usize> {
    if !text.starts_with(SKILL_PREFIX) {
        return None;
    }
    let name_end = SKILL_PREFIX.len() + text[SKILL_PREFIX.len()..].find('"')?;
    if name_end <= SKILL_PREFIX.len() {
        return None;
    }
    let name = &text[SKILL_PREFIX.len()..name_end];
    if name.contains('\n') || name.contains('[') || name.contains(']') {
        return None;
    }
    if !text[name_end..].starts_with(SKILL_SUFFIX) {
        return None;
    }
    let start = name_end + SKILL_SUFFIX.len();
    // Caller declined non-ASCII whitespace, so trimming here
    // matches Dart trim.
    if text[start..].trim().is_empty() {
        None
    } else {
        Some(start)
    }
}

/// Envelope code for a display row body, mirroring
/// CronTaskPrompt.matches up to the legacy session-id check.
#[flutter_rust_bridge::frb(sync)]
pub fn cron_task_prompt_code(body: String) -> i32 {
    // The hint itself carries an em dash, so non-ASCII text is
    // fine; only non-ASCII whitespace declines, because Dart
    // trim and Rust trim disagree on a few code points there.
    if body
        .chars()
        .any(|c| !c.is_ascii() && (c.is_whitespace() || c == '\u{feff}'))
    {
        return -1;
    }
    let text = body.replace("\r\n", "\n");
    if text.starts_with(CRON_HINT) {
        return 1;
    }
    let Some(skill_body) = skill_body_start(&text) else {
        return 0;
    };
    if let Some(instruction) = text.rfind(INSTRUCTION) {
        if instruction >= skill_body {
            let boundary = instruction + INSTRUCTION.len();
            return if text[boundary..].starts_with(CRON_HINT) {
                1
            } else {
                0
            };
        }
    }
    2
}

#[cfg(test)]
mod tests {
    use super::*;

    fn skill(name: &str, rest: &str) -> String {
        format!("{SKILL_PREFIX}{name}{SKILL_SUFFIX}{rest}")
    }

    #[test]
    fn cron_prompt_codes_match_dart() {
        assert_eq!(cron_task_prompt_code(format!("{CRON_HINT}report")), 1);
        assert_eq!(cron_task_prompt_code("hello".into()), 0);
        assert_eq!(cron_task_prompt_code(skill("x", "body")), 2);
        assert_eq!(
            cron_task_prompt_code(skill("x", &format!("body{INSTRUCTION}{CRON_HINT}go"))),
            1
        );
        assert_eq!(
            cron_task_prompt_code(skill("x", &format!("body{INSTRUCTION}do it"))),
            0
        );
        assert_eq!(cron_task_prompt_code(skill("", "body")), 0);
        assert_eq!(cron_task_prompt_code(skill("a[b", "body")), 0);
        assert_eq!(cron_task_prompt_code(skill("x", "  \n ")), 0);
        assert_eq!(cron_task_prompt_code("héllo".into()), 0);
        assert_eq!(cron_task_prompt_code(skill("x", "\u{a0}")), -1);
        assert_eq!(
            cron_task_prompt_code(format!("{CRON_HINT}report").replace('\n', "\r\n")),
            1
        );
    }
}
