//! Legacy background-message classification, ported from
//! `LegacyBackgroundMessage` in
//! `lib/core/models/legacy_background_message.dart`.
//!
//! Presentation-only compatibility for old untyped machine messages:
//! bounded field scans and fixed template boundaries, never wildcard
//! regexes. The literal templates below were extracted mechanically
//! from the Dart source. Returns a bitmask: 1 = isTask, 2 = isProcess.

#[derive(Clone, Copy)]
enum Validator {
    SingleLine,
    HeaderField,
    Token,
    Digits,
    SignedInteger,
    Attempt,
    LoopTick,
}

struct Envelope {
    prefix: &'static str,
    suffix: &'static str,
    between: &'static [&'static str],
    allow_empty_last: bool,
    validators: &'static [(usize, Validator)],
}

fn digits(text: &str) -> bool {
    !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit())
}

fn single_line(text: &str) -> bool {
    !text.contains('\n') && !text.contains('\r')
}

fn header_field(text: &str) -> bool {
    single_line(text) && !text.contains('[') && !text.contains(']')
}

fn token(text: &str) -> bool {
    single_line(text) && !text.contains(' ')
}

fn signed_integer(text: &str) -> bool {
    digits(text.strip_prefix('-').unwrap_or(text))
}

fn attempt(text: &str) -> bool {
    let mut parts = text.split('/');
    match (parts.next(), parts.next(), parts.next()) {
        (Some(a), Some(b), None) => digits(a) && digits(b),
        _ => false,
    }
}

fn loop_tick(text: &str) -> bool {
    let end = text.bytes().take_while(|b| b.is_ascii_digit()).count();
    end > 0 && header_field(text)
}

impl Validator {
    fn check(self, value: &str) -> bool {
        match self {
            Validator::SingleLine => single_line(value),
            Validator::HeaderField => header_field(value),
            Validator::Token => token(value),
            Validator::Digits => digits(value),
            Validator::SignedInteger => signed_integer(value),
            Validator::Attempt => attempt(value),
            Validator::LoopTick => loop_tick(value),
        }
    }
}

impl Envelope {
    fn matches(&self, text: &str) -> bool {
        if !text.starts_with(self.prefix) || !text.ends_with(self.suffix) {
            return false;
        }
        let end = text.len() - self.suffix.len();
        if end < self.prefix.len() {
            return false;
        }
        let mut cursor = self.prefix.len();
        let mut field = 0usize;
        for literal in self.between {
            let Some(rel) = text[cursor..].find(literal) else {
                return false;
            };
            let next = cursor + rel;
            if next <= cursor || next + literal.len() > end {
                return false;
            }
            if !self.valid_field(field, &text[cursor..next]) {
                return false;
            }
            field += 1;
            cursor = next + literal.len();
        }
        if !(if self.allow_empty_last {
            cursor <= end
        } else {
            cursor < end
        }) {
            return false;
        }
        self.valid_field(field, &text[cursor..end])
    }

    fn valid_field(&self, index: usize, value: &str) -> bool {
        self.validators
            .iter()
            .find(|(i, _)| *i == index)
            .is_none_or(|(_, validator)| validator.check(value))
    }
}

fn envelope(prefix: &'static str, suffix: &'static str) -> Envelope {
    Envelope {
        prefix,
        suffix,
        between: &[],
        allow_empty_last: false,
        validators: &[],
    }
}

// Stop at the FIRST complete outer frame, exactly like Dart.
fn single_bracket_frame(text: &str) -> bool {
    if !text.starts_with('[') || !text.ends_with(']') {
        return false;
    }
    let mut depth: i64 = 0;
    for (index, byte) in text.bytes().enumerate() {
        match byte {
            b'[' => depth += 1,
            b']' => {
                depth -= 1;
                if depth == 0 {
                    return index == text.len() - 1;
                }
                if depth < 0 {
                    return false;
                }
            }
            _ => {}
        }
    }
    false
}

fn is_model_switch(text: &str) -> bool {
    const PREFIX: &str = "[System: The active model for this chat has changed to ";
    const SUFFIX: &str = ". From this point forward, use this runtime metadata when answering questions about what model/provider is active.]";
    if !envelope(PREFIX, SUFFIX).matches(text) {
        return false;
    }
    let name = &text[PREFIX.len()..text.len() - SUFFIX.len()];
    !name.contains('\n') && !name.contains('[') && !name.contains(']')
}

fn is_personality_switch(text: &str) -> bool {
    envelope(
        "[System: The user has changed the assistant's personality. From this point forward, adopt the following persona and respond accordingly: ",
        "]",
    )
    .matches(text)
        && single_bracket_frame(text)
}

fn is_mcp_reload(text: &str) -> bool {
    const PREFIX: &str = "[IMPORTANT: MCP servers have been reloaded. ";
    const SUFFIX: &str =
        ". The tool list for this conversation has been updated accordingly.]";
    if !envelope(PREFIX, SUFFIX).matches(text) || !single_bracket_frame(text) {
        return false;
    }
    let body = &text[PREFIX.len()..text.len() - SUFFIX.len()];
    if body.contains('\n') {
        return false;
    }
    let value = match body.rfind(". ") {
        Some(boundary) => &body[boundary + 2..],
        None => body,
    };
    if value == "No MCP tools available" {
        return true;
    }
    const TOOLS: &str = " MCP tool(s) now available";
    value
        .strip_suffix(TOOLS)
        .is_some_and(digits)
}

fn is_delivery_mirror(text: &str) -> bool {
    for prefix in ["[Cron delivery: ", "[Webhook delivery: "] {
        if !text.starts_with(prefix) {
            continue;
        }
        let Some(rel) = text[prefix.len()..].find("]\n") else {
            return false;
        };
        let boundary = prefix.len() + rel;
        if boundary <= prefix.len() || boundary + 2 >= text.len() {
            return false;
        }
        let name = &text[prefix.len()..boundary];
        return !name.contains('\n') && !name.contains('[') && !name.contains(']');
    }
    false
}

fn is_process_completion_header(header: &str) -> bool {
    const PREFIX: &str = "[IMPORTANT: Background process ";
    if !header.starts_with(PREFIX) || !header.ends_with(").") {
        return false;
    }
    let Some(rel) = header[PREFIX.len()..].find(' ') else {
        return false;
    };
    let id_end = PREFIX.len() + rel;
    if id_end <= PREFIX.len() {
        return false;
    }
    let Some(exit) = header.rfind(" (exit code ") else {
        return false;
    };
    if exit <= id_end + 1 {
        return false;
    }
    let status = &header[id_end + 1..exit];
    if !matches!(
        status,
        "completed normally"
            | "exited"
            | "marked lost because the process backend disappeared"
            | "failed to start"
    ) && !(status.starts_with("terminated by ")
        && status.len() > "terminated by ".len())
    {
        return false;
    }
    let mut code = &header[exit + " (exit code ".len()..header.len() - 2];
    if let Some(stripped) = code.strip_suffix(", SIGTERM") {
        code = stripped;
    }
    code == "?" || digits(code.strip_prefix('-').unwrap_or(code))
}

fn is_watch_header(header: &str) -> bool {
    const PREFIX: &str = "[IMPORTANT: Background process ";
    if !header.starts_with(PREFIX) || !header.ends_with("\".") {
        return false;
    }
    let Some(rel) = header[PREFIX.len()..].find(' ') else {
        return false;
    };
    let id_end = PREFIX.len() + rel;
    id_end > PREFIX.len()
        && header[id_end..].starts_with(" matched watch pattern \"")
        && header.len() > id_end + " matched watch pattern \"".len() + 2
}

fn is_process_heartbeat_header(header: &str) -> bool {
    const PREFIX: &str = "[Background process ";
    const SUFFIX: &str =
        "s when there is new output; you will also be told when it exits).";
    if !header.starts_with(PREFIX) || !header.ends_with(SUFFIX) {
        return false;
    }
    let Some(rel) = header[PREFIX.len()..].find(' ') else {
        return false;
    };
    let id_end = PREFIX.len() + rel;
    if id_end <= PREFIX.len() || !header[id_end..].starts_with(" heartbeat #") {
        return false;
    }
    let sequence_start = id_end + " heartbeat #".len();
    let Some(age_rel) = header[sequence_start..].find(" — still running after ") else {
        return false;
    };
    let age = sequence_start + age_rel;
    let Some(interval) = header.rfind(" (next in ") else {
        return false;
    };
    age > sequence_start
        && digits(&header[sequence_start..age])
        && interval > age + " — still running after ".len()
        && digits(&header[interval + " (next in ".len()..header.len() - SUFFIX.len()])
}

fn header_is(line: &str, kind: &str) -> bool {
    let prefix = format!("[ASYNC DELEGATION {kind} — ");
    if !line.starts_with(&prefix) || !line.ends_with(']') {
        return false;
    }
    let id = &line[prefix.len()..line.len() - 1];
    !id.is_empty() && !id.contains('[') && !id.contains(']')
}

const SINGLE_DELEGATION_INTRO: &str = "A background subagent you dispatched earlier has finished. You may have moved on since dispatching it; the full task source is below so you can act on the result or re-dispatch if things have changed.";
const BATCH_INTRO_PREFIX: &str = "A background fan-out unit you dispatched earlier — ";
const BATCH_INTRO_SUFFIX: &str = " — has finished; its consolidated results are below. Any other units from the same delegate_task call report separately as they finish. You may have moved on since dispatching — act on these or re-dispatch if things have changed. If you are still waiting on siblings, end your turn after acting on this one.";
const FAILED_DELEGATION_INTRO: &str = "One subagent in a background fan-out you dispatched has failed while its siblings are still running. The batch's consolidated results will still arrive when the last sibling finishes; this is an early warning so you can re-dispatch or investigate now instead of then.";

fn is_delegation_role(line: &str, batch: bool) -> bool {
    if !line.starts_with("Role: ") {
        return false;
    }
    const MODEL_LABEL: &str = "   Model: ";
    let Some(rel) = line[6..].find(MODEL_LABEL) else {
        return false;
    };
    let model = 6 + rel;
    if model <= 6 || model + MODEL_LABEL.len() >= line.len() {
        return false;
    }
    if !batch {
        return true;
    }
    const DURATION_LABEL: &str = "   Total duration: ";
    let Some(rel) = line[model + MODEL_LABEL.len()..].find(DURATION_LABEL) else {
        return false;
    };
    let duration = model + MODEL_LABEL.len() + rel;
    duration > model + MODEL_LABEL.len()
        && duration + DURATION_LABEL.len() < line.len() - 1
        && line.ends_with('s')
}

fn batch_task_start(line: &str) -> bool {
    for prefix in ["--- ✓ TASK ", "--- ✗ TASK ", "--- ⚠ TASK "] {
        if !line.starts_with(prefix) {
            continue;
        }
        return match line[prefix.len()..].find(": ") {
            Some(rel) => {
                let colon = prefix.len() + rel;
                colon > prefix.len() && attempt(&line[prefix.len()..colon])
            }
            None => false,
        };
    }
    false
}

fn is_delegation_failure(lines: &[&str]) -> bool {
    if lines[1] != FAILED_DELEGATION_INTRO {
        return false;
    }
    let address = &lines[0][..lines[0].len() - 1];
    let Some(task) = address.rfind(", task ") else {
        return false;
    };
    if !attempt(&address[task + ", task ".len()..]) {
        return false;
    }
    let mut status: Option<usize> = None;
    for (index, line) in lines.iter().enumerate().skip(2) {
        if line.starts_with("Status: ")
            && line.contains("   Duration: ")
            && line.ends_with('s')
        {
            status = Some(index);
        }
    }
    let Some(status) = status else {
        return false;
    };
    if status > 2 && !lines[2].starts_with("Task: ") {
        return false;
    }
    let mut tail = status + 1;
    if tail < lines.len() && lines[tail].starts_with("Error: ") {
        tail += 1;
    }
    if tail < lines.len() && lines[tail].starts_with("Live transcript: ") {
        tail += 1;
    }
    tail == lines.len()
}

fn is_delegation_result(text: &str) -> bool {
    if !text.starts_with("[ASYNC DELEGATION ") {
        return false;
    }
    let lines: Vec<&str> = text.split('\n').collect();
    if lines.len() < 3 {
        return false;
    }
    if header_is(lines[0], "TASK FAILED") {
        return is_delegation_failure(&lines);
    }
    if header_is(lines[0], "COMPLETE") {
        if lines[1] != SINGLE_DELEGATION_INTRO {
            return false;
        }
        let mut has_goal = false;
        let mut has_role = false;
        for index in 2..lines.len() - 1 {
            let line = lines[index];
            if line.starts_with("Original goal: ") {
                has_goal = true;
            }
            if has_goal && is_delegation_role(line, false) {
                has_role = true;
            }
            if has_role && line == "--- RESULT ---" {
                let status = lines[index - 1];
                if status.starts_with("Status: ")
                    && status.contains("   API calls: ")
                    && status.contains("   Duration: ")
                {
                    return true;
                }
            }
        }
        return false;
    }
    if !header_is(lines[0], "BATCH COMPLETE")
        || !envelope(BATCH_INTRO_PREFIX, BATCH_INTRO_SUFFIX).matches(lines[1])
    {
        return false;
    }
    let mut has_role = false;
    let mut has_task_header = false;
    for line in &lines[2..lines.len() - 1] {
        if is_delegation_role(line, true) {
            has_role = true;
        }
        if !has_role {
            continue;
        }
        if *line == "--- ERROR ---" {
            return true;
        }
        if batch_task_start(line) {
            has_task_header = true;
        }
        if has_task_header && line.contains("  (status=") && line.ends_with(") ---") {
            return true;
        }
    }
    false
}

fn is_task(text: &str) -> bool {
    FIXED_TASKS.contains(&text)
        || is_model_switch(text)
        || is_personality_switch(text)
        || is_mcp_reload(text)
        || is_delivery_mirror(text)
        || is_delegation_result(text)
        || TASK_TEMPLATES.iter().any(|template| template.matches(text))
}

fn is_process(text: &str) -> bool {
    if !single_bracket_frame(text) {
        return false;
    }
    if PROCESS_NOTICES.iter().any(|template| template.matches(text)) {
        return true;
    }
    let Some(newline) = text.find('\n') else {
        return false;
    };
    let header = &text[..newline];
    let output_label = if is_process_completion_header(header) {
        "\nOutput:\n"
    } else if is_watch_header(header) {
        "\nMatched output:\n"
    } else if is_process_heartbeat_header(header) {
        "\nOutput since last heartbeat:\n"
    } else {
        return false;
    };
    let mut command = newline + 1;
    if !text[command..].starts_with("Command: ") {
        let attribution = &text[command..];
        if !attribution.starts_with("Started by subagent sa-")
            && !attribution.starts_with(
                "Handed off to you by a subagent before it finished. Purpose: ",
            )
        {
            return false;
        }
        let Some(rel) = text[command..].find("\nCommand: ") else {
            return false;
        };
        command += rel + 1;
    }
    match text[command + "Command: ".len()..].find(output_label) {
        Some(rel) => command + "Command: ".len() + rel > command + "Command: ".len(),
        None => false,
    }
}

/// Classify a legacy background message: bit 1 = task, bit 2 = process.
#[flutter_rust_bridge::frb(sync)]
pub fn classify_legacy_background(body: String) -> i32 {
    let text = body.replace("\r\n", "\n");
    let mut mask = 0;
    if is_task(&text) {
        mask |= 1;
    }
    if is_process(&text) {
        mask |= 2;
    }
    mask
}

const FIXED_TASKS: &[&str] = &[
    "[System: The previous response was cut off by a network error mid-stream — a transport interruption, NOT a change in your capabilities. Your tools are still fully available; call them as normal and ignore any earlier claim that you lack tool access. Continue the task from where you left off. Do not restart or repeat prior text.]",
    "[System: The previous response was cut off by a network error mid-stream. Continue exactly where you left off. Do not restart or repeat prior text. Finish the answer directly.]",
    "[System: Your previous response was truncated by the output length limit. Continue exactly where you left off. Do not restart or repeat prior text. Finish the answer directly.]",
    "[System: Your previous response contained only internal reasoning and never produced a visible answer or tool call. Do not keep thinking. Produce your final answer as plain text now (or make the tool call you were planning).]",
    "[System: Continue now. Execute the required tool calls and only send your final answer after completing the task.]",
    "[System: Your previous message ended the turn with a fragment that is not a usable answer. If the task is unfinished, continue it and then give the complete answer. If that fragment WAS your complete answer, send it again exactly as before.]",
    "Your previous turn indicated a tool call but none was included. Do not narrate a plan or restate intent — issue the actual tool call now to continue the task.",
    "You just executed tool calls but returned an empty response. Please process the tool results above and continue with the task.",
    "Continue from the compressed conversation context above. This marker exists because no human user turn was available.",
    "Continue from the compressed conversation context above. This marker exists because the compacted transcript contained no preserved user turn.",
    "You've reached the maximum number of tool-calling iterations allowed. Please provide a final response summarizing what you've found and accomplished so far, without calling any more tools.",
    "(imported conversation begins with an assistant reply)",
    "[System: The user has cleared the personality overlay. From this point forward, respond in your normal default style.]",
    "[System note: The user invoked /browser connect and connected your browser tools to a Chromium-family dev/debug browser via Chrome DevTools Protocol. Your browser_navigate, browser_snapshot, browser_click, and other browser tools now control that CDP browser. The command itself is a signal that using browser tools for their current browser-related request is expected; do not wait for separate permission just because CDP is connected. This is typically a Hermes-managed isolated debug profile, not the user's main everyday browser. It is still user-visible and may contain pages, logged-in sessions, or cookies in that debug profile, so avoid destructive actions, closing tabs, or navigating away unless the user's task calls for it.]",
    "[System note: The user has disconnected the browser tools from their live Chromium-family browser. Browser tools are back to default mode (headless local browser or cloud provider).]",
];

const TASK_TEMPLATES: &[Envelope] = &[
    Envelope {
        prefix: "[System: Your previous tool call (",
        suffix: ") was too large and the stream timed out before it could be delivered. Do NOT retry the same tool call with the same large content. Instead, break the content into multiple smaller tool calls (e.g. use multiple patch calls or write smaller files). Each tool call's arguments must be under ~8K tokens to avoid stream timeouts. The cut was a transport interruption, not a capability change — your tools remain fully available.]",
        between: &[],
        allow_empty_last: false,
        validators: &[(0, Validator::SingleLine)],
    },
    Envelope {
        prefix: "[System note: Your previous turn was interrupted mid-run — the app or its backend process stopped before the turn could finish. Some of the work may already be complete; check the current state before redoing anything, then finish the task. The interrupted request was:]\n\n",
        suffix: "",
        between: &[],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[Heartbeat — recurring instruction, fires every ",
        suffix: "\n\nIf there is nothing meaningful to do or report for this instruction right now, reply briefly that nothing has changed and stop — do not invent work.",
        between: &["]\n"],
        allow_empty_last: false,
        validators: &[(0, Validator::HeaderField)],
    },
    Envelope {
        prefix: "[Continuing toward your standing goal]\nGoal: ",
        suffix: "\n\nContinue working toward this goal. Take the next concrete step. If you believe the goal is complete, state so explicitly and stop. If you are blocked and need input from the user, say so clearly and stop.",
        between: &[],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[Continuing toward your standing goal]\nGoal: ",
        suffix: "\n\nContinue working toward the outcome above. Take the next concrete step. Stay within the stated boundaries and do not violate the constraints. Before claiming the goal is done, satisfy the Verification criterion and show the concrete evidence (command output, file contents, test result). If you hit the stated stop condition or are otherwise blocked and need user input, say so clearly and stop.",
        between: &["\n\nCompletion contract:\n"],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[Continuing toward your standing goal]\nGoal: ",
        suffix: "\n\nContinue working toward the goal AND all additional criteria. Take the next concrete step. If you believe the goal and every additional criterion are complete, state so explicitly and stop. If you are blocked and need input from the user, say so clearly and stop.",
        between: &["\n\nAdditional criteria the user added mid-loop:\n"],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[Continuing toward your standing goal — a quality gate failed]\nGoal: ",
        suffix: "\n```\n\nFix the underlying problem so this gate passes, then re-run it to confirm. Do not declare the goal complete while any gate fails. If the gate itself is wrong or cannot pass, say so clearly and stop.",
        between: &["\n\nThe quality gate command below must pass before this goal can be declared done, and it just failed (attempt ", "):\n  $ ", "\nExit code: ", "\nOutput (tail):\n```\n"],
        allow_empty_last: true,
        validators: &[(1, Validator::Attempt), (2, Validator::SingleLine), (3, Validator::SignedInteger)],
    },
    Envelope {
        prefix: "[/loop wakeup #",
        suffix: "\n\nThis is an automatic wakeup from the /loop the user set. Perform the task now against the CURRENT state (re-check files, processes, or services fresh — do not assume anything from earlier iterations still holds). Report concisely what you found or did this iteration.\nIf the task is now complete, no longer applicable, or the thing you were watching has finished, say so and end your reply with LOOP_COMPLETE on its own line — that stops the loop.",
        between: &["]\nRecurring task: "],
        allow_empty_last: false,
        validators: &[(0, Validator::LoopTick)],
    },
    Envelope {
        prefix: "[/loop wakeup #",
        suffix: "\n\nThis is an automatic wakeup from the /loop the user set. Perform the task now against the CURRENT state (re-check files, processes, or services fresh — do not assume anything from earlier iterations still holds). Report concisely what you found or did this iteration, and show concrete evidence of the stop condition's status.\nIf the stop condition is met, or the task is no longer applicable, say so and end your reply with LOOP_COMPLETE on its own line — that stops the loop.",
        between: &["]\nRecurring task: ", "\n\nStop condition: "],
        allow_empty_last: false,
        validators: &[(0, Validator::LoopTick)],
    },
    Envelope {
        prefix: "Your previous final response was rejected by the output contract validator. Validation errors:\n- ",
        suffix: "\n\nReply with ONLY the corrected JSON object matching the OUTPUT CONTRACT schema from your task context. No prose, no explanations.",
        between: &[],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[System note: the language server reported problems in files you edited this turn, after those tool results had returned. Fix them if they are real, then give your final answer.]\n\n",
        suffix: "",
        between: &[],
        allow_empty_last: false,
        validators: &[],
    },
    Envelope {
        prefix: "[System: the previous turn ended UNFINISHED — the API call failed after all retries and the turn was interrupted (recovery attempt ",
        suffix: "` is still `running`. This is the SAME session, with your full context — nothing you already read, wrote, or computed is lost. Do NOT start over.\n\nDo this immediately:\n1. If the interrupted turn was mid tool-call, re-check the on-disk state of whatever it was writing before continuing (the action may not have executed).\n2. Continue the task from where it stopped and finish any remaining deliverable.\n3. End with a terminal `kanban_complete(summary=..., artifacts=[...])` if the work is done, or `kanban_block(reason=...)` if you are blocked.]",
        between: &["). Error: ", ".\n\nTask `"],
        allow_empty_last: false,
        validators: &[(0, Validator::Attempt), (1, Validator::SingleLine), (2, Validator::SingleLine)],
    },
];

const PROCESS_NOTICES: &[Envelope] = &[
    Envelope {
        prefix: "[IMPORTANT: Watch patterns disabled for process ",
        suffix: "Falling back to notify_on_complete semantics; you'll get exactly one notification when the process exits.]",
        between: &[" — "],
        allow_empty_last: false,
        validators: &[(0, Validator::Token), (1, Validator::SingleLine)],
    },
    Envelope {
        prefix: "[IMPORTANT: Watch-pattern overflow: >",
        suffix: "s.]",
        between: &[" notifications in ", "s across all processes. Suppressing further watch_match events for "],
        allow_empty_last: false,
        validators: &[(0, Validator::Digits), (1, Validator::Digits), (2, Validator::Digits)],
    },
    Envelope {
        prefix: "[IMPORTANT: Watch-pattern notifications resumed. ",
        suffix: " match event(s) were suppressed during the flood.]",
        between: &[],
        allow_empty_last: false,
        validators: &[(0, Validator::Digits)],
    },
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fixed_and_templates_are_tasks() {
        for fixed in FIXED_TASKS {
            assert_eq!(classify_legacy_background(fixed.to_string()) & 1, 1);
        }
        assert_eq!(
            classify_legacy_background(
                "[System: The active model for this chat has changed to gpt-x. From this point forward, use this runtime metadata when answering questions about what model/provider is active.]"
                    .to_string()
            ),
            1
        );
        assert_eq!(
            classify_legacy_background(
                "[Heartbeat — recurring instruction, fires every 5m]\ncheck things\n\nIf there is nothing meaningful to do or report for this instruction right now, reply briefly that nothing has changed and stop — do not invent work."
                    .to_string()
            ) & 1,
            1
        );
        assert_eq!(classify_legacy_background("hello".to_string()), 0);
        assert_eq!(
            classify_legacy_background(
                "[System: The active model for this chat has changed to a\nb. From this point forward, use this runtime metadata when answering questions about what model/provider is active.]"
                    .to_string()
            ),
            0
        );
    }

    #[test]
    fn process_frames() {
        let done = "[IMPORTANT: Background process proc_1 completed normally (exit code 0).\nCommand: ls\nOutput:\nfile.txt]";
        assert_eq!(classify_legacy_background(done.to_string()) & 2, 2);
        let human = "[IMPORTANT: Background process proc_1 completed normally (exit code 0).\nCommand: ls\nOutput:\nfile.txt] thanks";
        assert_eq!(classify_legacy_background(human.to_string()), 0);
        let notice = "[IMPORTANT: Watch-pattern overflow: >3 notifications in 10s across all processes. Suppressing further watch_match events for 60s.]";
        assert_eq!(classify_legacy_background(notice.to_string()) & 2, 2);
    }

    #[test]
    fn delegation_complete() {
        let text = format!(
            "[ASYNC DELEGATION COMPLETE — abc]\n{SINGLE_DELEGATION_INTRO}\nOriginal goal: x\nRole: dev   Model: m\nStatus: ok   API calls: 2   Duration: 3s\n--- RESULT ---\ndone"
        );
        assert_eq!(classify_legacy_background(text) & 1, 1);
    }
}

