//! Remote kanban and remote bots decisions.
//! Dart keeps HTTP/RPC, JSON maps, objects, timers, sockets and the
//! originals as fallback. No secret crosses: only board/bot names, ids,
//! titles, counts and booleans (the sudo password and avatar/thumbnail
//! payloads never enter Rust; only their presence/length gates do).
//! String inputs Dart trims/lowercases decline non-ASCII so Unicode
//! semantics stay exact in the Dart fallback.

fn dart_trim_ascii(s: &str) -> &str {
    s.trim_matches(|c| matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' '))
}

fn plan1(value: String) -> Vec<String> {
    vec!["1".into(), value]
}

fn decline() -> Vec<String> {
    vec!["-1".into()]
}

// ---- Remote kanban ----

/// KanbanBoardMeta.activeWorkCount.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_active_count(running: i64, ready: i64) -> i64 {
    running.wrapping_add(ready)
}

/// KanbanBoardMeta.fromJson slug/name identity: ["1", slug, name],
/// ["-1"] decline non-ASCII (Unicode trim stays Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn rk_board_identity_plan(slug: Option<String>, name: Option<String>) -> Vec<String> {
    if slug.as_deref().is_some_and(|s| !s.is_ascii())
        || name.as_deref().is_some_and(|s| !s.is_ascii())
    {
        return decline();
    }
    let slug_trimmed = dart_trim_ascii(slug.as_deref().unwrap_or("default"));
    let name_trimmed = dart_trim_ascii(name.as_deref().unwrap_or(slug_trimmed));
    let slug_out = if slug_trimmed.is_empty() {
        "default"
    } else {
        slug_trimmed
    };
    let name_out = if name_trimmed.is_empty() {
        slug_out
    } else {
        name_trimmed
    };
    vec!["1".into(), slug_out.into(), name_out.into()]
}

/// Trimmed-or-null clean (assignee, session id, orchestration fields,
/// decompose text): ["1", trimmed], ["0"] null/empty, ["-1"] non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_clean_plan(value: Option<String>) -> Vec<String> {
    let Some(v) = value else {
        return vec!["0".into()];
    };
    if !v.is_ascii() {
        return decline();
    }
    let t = dart_trim_ascii(&v);
    if t.is_empty() {
        vec!["0".into()]
    } else {
        plan1(t.into())
    }
}

/// Trimmed non-empty string list (skills, warnings): ["1", ...items],
/// ["-1"] decline if any item is non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_clean_list_plan(values: Vec<String>) -> Vec<String> {
    if values.iter().any(|v| !v.is_ascii()) {
        return decline();
    }
    let mut out = vec!["1".to_string()];
    out.extend(
        values
            .iter()
            .map(|v| dart_trim_ascii(v))
            .filter(|t| !t.is_empty())
            .map(str::to_string),
    );
    out
}

/// KanbanTaskCard archived flag: archived == true || status == 'archived'.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_archived_code(archived: bool, status: String) -> i32 {
    i32::from(archived || status == "archived")
}

/// KanbanBoardSnapshot column order: workflow columns first, then extra
/// columns in wire order (duplicates preserved, as the Dart original).
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_order_plan(names: Vec<String>) -> Vec<String> {
    const WORKFLOW: [&str; 8] = [
        "triage",
        "todo",
        "scheduled",
        "ready",
        "running",
        "blocked",
        "review",
        "done",
    ];
    let mut out: Vec<String> = WORKFLOW.iter().map(|s| s.to_string()).collect();
    out.extend(
        names
            .into_iter()
            .filter(|n| !WORKFLOW.contains(&n.as_str())),
    );
    out
}

/// KanbanBoardSnapshot.activeWorkCount from column names and lengths.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_snapshot_active_count(names: Vec<String>, lengths: Vec<i64>) -> i64 {
    names
        .iter()
        .zip(lengths.iter())
        .filter(|(name, _)| name.as_str() == "running" || name.as_str() == "ready")
        .fold(0i64, |total, (_, len)| total.wrapping_add(*len))
}

/// KanbanBoardPreferences scope: ["1", scope], ["-1"] non-ASCII profile.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_prefs_scope_plan(connection_id: String, profile: Option<String>) -> Vec<String> {
    if profile.as_deref().is_some_and(|p| !p.is_ascii()) {
        return decline();
    }
    let trimmed = profile.as_deref().map(dart_trim_ascii).unwrap_or("");
    let scope_profile = if trimmed.is_empty() {
        "default"
    } else {
        trimmed
    };
    plan1(format!("kanban.v1.{connection_id}.{scope_profile}"))
}

/// KanbanBoardPreferences.setBoardPinned next list.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_pinned_plan(current: Vec<String>, slug: String, pinned: bool) -> Vec<String> {
    let mut next = current;
    if pinned {
        if !next.contains(&slug) {
            next.push(slug);
        }
    } else if let Some(at) = next.iter().position(|s| *s == slug) {
        next.remove(at);
    }
    next
}

/// KanbanBoardPreferences.movePinnedBoard: ["1", ...next], ["0"] no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_move_pinned_plan(current: Vec<String>, slug: String, target: String) -> Vec<String> {
    let from = current.iter().position(|s| *s == slug);
    let to = current.iter().position(|s| *s == target);
    let (Some(from), Some(to)) = (from, to) else {
        return vec!["0".into()];
    };
    if from == to {
        return vec!["0".into()];
    }
    let mut next = current;
    let moved = next.remove(from);
    next.insert(to, moved);
    let mut out = vec!["1".to_string()];
    out.extend(next);
    out
}

/// kanbanBoards current pointer: (current ?? 'default').trim(); an empty
/// string stays empty. ["1", current], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_current_board_plan(current: Option<String>) -> Vec<String> {
    if current.as_deref().is_some_and(|c| !c.is_ascii()) {
        return decline();
    }
    plan1(dart_trim_ascii(current.as_deref().unwrap_or("default")).into())
}

/// KanbanDispatchReceipt spawned count.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_spawned_count(is_list: bool, len: i64) -> i64 {
    if is_list { len } else { 0 }
}

/// KanbanDecomposeOutcome child ids: non-empty ids, order preserved.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_child_ids_plan(ids: Vec<String>) -> Vec<String> {
    let mut out = vec!["1".to_string()];
    out.extend(ids.into_iter().filter(|id| !id.is_empty()));
    out
}

/// watchKanbanEvents frame gate: cursor present and events is a list.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_events_gate_code(has_cursor: bool, events_is_list: bool) -> i32 {
    i32::from(has_cursor && events_is_list)
}

/// Non-empty string gate (export archive, import board, linked task id).
#[flutter_rust_bridge::frb(sync)]
pub fn rk_nonempty_gate_code(value: Option<String>) -> i32 {
    i32::from(value.is_some_and(|v| !v.is_empty()))
}

/// Null-coalescing default (workspace kind, room name, schedules):
/// an empty string stays empty, only null takes the default.
#[flutter_rust_bridge::frb(sync)]
pub fn rk_null_or(value: Option<String>, fallback: String) -> String {
    value.unwrap_or(fallback)
}

// ---- Remote bots ----

/// botHandleFor.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_handle(name: String) -> String {
    if name == "default" {
        "hermes".into()
    } else {
        name
    }
}

/// BotRosterProfile.title: ["1", title], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_title_plan(
    own: Option<String>,
    display_name: String,
    name: String,
) -> Vec<String> {
    if own.as_deref().is_some_and(|o| !o.is_ascii()) {
        return decline();
    }
    if let Some(own) = own.as_deref() {
        let t = dart_trim_ascii(own);
        if !t.is_empty() {
            return plan1(t.into());
        }
    }
    if !display_name.is_empty() && display_name != name {
        plan1(display_name)
    } else {
        plan1(name)
    }
}

/// BotRosterProfile.activity: newer of creation ms and last-active s.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_activity_value(created: Option<f64>, last_active: f64) -> f64 {
    let made = created.unwrap_or(0.0);
    if made > last_active * 1000.0 {
        made
    } else {
        last_active * 1000.0
    }
}

/// BotRosterProfile.fromJson lastActive reduce (a > b ? a : b).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_last_active(canonical: f64, last: f64) -> f64 {
    if canonical > last { canonical } else { last }
}

/// BotRosterProfile.fromJson activity session pick: 0 canonical, 1 last.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_activity_pick_code(
    has_canonical: bool,
    has_last: bool,
    canonical_active: f64,
    last_active: f64,
) -> i32 {
    if has_canonical && has_last {
        i32::from(canonical_active < last_active)
    } else {
        i32::from(!has_canonical)
    }
}

/// BotRosterProfile lookRevision: -1 no revisions map, the revision when
/// it is a non-negative int, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_look_revision(has_map: bool, revision: Option<i64>) -> i64 {
    if !has_map {
        -1
    } else {
        revision.filter(|n| *n >= 0).unwrap_or(0)
    }
}

/// botDesktopDisplayName: ["1", name], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_desktop_name_plan(
    own: Option<String>,
    display_name: String,
    name: String,
) -> Vec<String> {
    if own.as_deref().is_some_and(|o| !o.is_ascii())
        || !display_name.is_ascii()
        || !name.is_ascii()
    {
        return decline();
    }
    if let Some(own) = own.as_deref() {
        let t = dart_trim_ascii(own);
        if !t.is_empty() {
            return plan1(t.into());
        }
    }
    let display_trimmed = dart_trim_ascii(&display_name);
    if !display_trimmed.is_empty() {
        return plan1(display_trimmed.into());
    }
    if dart_trim_ascii(&name).eq_ignore_ascii_case("default") {
        return plan1("Hermes".into());
    }
    // [-_]+ -> ' ', trim, then uppercase each \b\w (ASCII word boundary).
    let mut spaced = String::new();
    let mut in_sep = false;
    for c in name.chars() {
        if c == '-' || c == '_' {
            if !in_sep {
                spaced.push(' ');
            }
            in_sep = true;
        } else {
            spaced.push(c);
            in_sep = false;
        }
    }
    let trimmed = dart_trim_ascii(&spaced);
    let mut out = String::new();
    let mut prev_word = false;
    for c in trimmed.chars() {
        let word = c.is_ascii_alphanumeric() || c == '_';
        if word && !prev_word {
            out.extend(c.to_uppercase());
        } else {
            out.push(c);
        }
        prev_word = word;
    }
    plan1(out)
}

/// filterBotRoster needle: ["1", needle], ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_filter_needle_plan(query: String) -> Vec<String> {
    if !query.is_ascii() {
        return decline();
    }
    let needle = dart_trim_ascii(&query).to_ascii_lowercase();
    plan1(needle.strip_prefix('@').unwrap_or(&needle).into())
}

/// filterBotRoster row match: 1 match, 0 no match, -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_filter_match_code(texts: Vec<String>, needle: String) -> i32 {
    if texts.iter().any(|t| !t.is_ascii()) || !needle.is_ascii() {
        return -1;
    }
    i32::from(
        texts
            .iter()
            .any(|t| t.to_ascii_lowercase().contains(&needle)),
    )
}

/// botProfileIdentity entered/title: ["1", entered, title],
/// ["-1"] decline non-ASCII (slug itself is already a Rust port).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_identity_plan(name: String, title: String) -> Vec<String> {
    if !name.is_ascii() || !title.is_ascii() {
        return decline();
    }
    let entered = dart_trim_ascii(&name);
    let typed = dart_trim_ascii(&title);
    let title_out = if !typed.is_empty() {
        typed
    } else if entered.bytes().any(|b| !(0x20..=0x7e).contains(&b)) {
        entered
    } else {
        ""
    };
    vec!["1".into(), entered.into(), title_out.into()]
}

/// BotProfileConfigured.failed keys, in applied order.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_failed_keys(keys: Vec<String>, values: Vec<bool>) -> Vec<String> {
    keys.into_iter()
        .zip(values)
        .filter(|(_, applied)| !applied)
        .map(|(key, _)| key)
        .collect()
}

/// BotProfileConfigured.fromJson confirm/conflict:
/// ["1", has_confirm_message, message, ui_meta_conflict].
#[flutter_rust_bridge::frb(sync)]
pub fn rb_configured_plan(
    confirm_required: bool,
    confirm_message: Option<String>,
    applied_is_map: bool,
    conflicts_is_map: bool,
) -> Vec<String> {
    vec![
        "1".into(),
        if confirm_required { "1" } else { "0" }.into(),
        if confirm_required {
            confirm_message.unwrap_or_default()
        } else {
            String::new()
        },
        if applied_is_map && conflicts_is_map {
            "1"
        } else {
            "0"
        }
        .into(),
    ]
}

/// RoutineJob.splitTags: ["1", bot, title], ["-1"] decline non-ASCII or
/// a line terminator (Dart regex `.`/`$` semantics stay in the fallback).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_routine_split_plan(raw_name: String) -> Vec<String> {
    if !raw_name.is_ascii() || raw_name.contains('\n') || raw_name.contains('\r') {
        return decline();
    }
    let trimmed = dart_trim_ascii(&raw_name);
    let lower = trimmed.to_ascii_lowercase();
    if let Some(rest) = lower.strip_prefix("[bot:") {
        let capture_len = rest
            .bytes()
            .take_while(|b| b.is_ascii_alphanumeric() || *b == b'_' || *b == b'-')
            .count();
        let capture = &rest[..capture_len];
        let valid_start = capture
            .bytes()
            .next()
            .is_some_and(|b| b.is_ascii_alphanumeric());
        // The regex capture is greedy but must be followed by ']'; the
        // capture charset excludes ']', so the longest run is the match.
        if valid_start && rest[capture_len..].starts_with(']') {
            let title_at = trimmed.len() - (rest.len() - capture_len - 1);
            let title = dart_trim_ascii(&trimmed[title_at..]);
            return vec!["1".into(), capture.into(), title.into()];
        }
    }
    vec!["1".into(), String::new(), trimmed.into()]
}

/// RoutineJob.fromJson enabled: enabled != false && state != 'paused'.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_routine_enabled_code(enabled_is_false: bool, state: String) -> i32 {
    i32::from(!enabled_is_false && state != "paused")
}

/// RoutineJob.isLegacyDelegated (bot already split by splitTags).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_legacy_code(prompt_preview: String, bot: String) -> i32 {
    i32::from(
        prompt_preview.starts_with("You are running the scheduled routine \"")
            && !bot.is_empty(),
    )
}

/// RoomMember.title.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_member_title(display_name: String, handle: String, profile: String) -> String {
    if !display_name.is_empty() {
        display_name
    } else if !handle.is_empty() {
        handle
    } else {
        profile
    }
}

/// Non-empty-or-fallback id choice (member id, job id).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_nonempty_or(candidate: Option<String>, fallback: String) -> String {
    candidate.filter(|c| !c.is_empty()).unwrap_or(fallback)
}

/// RoomCapabilities maxLogLimit default.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_max_log(value: Option<i64>) -> i64 {
    value.unwrap_or(500)
}

/// RoomSendResult accepted: accepted != false.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_send_accepted_code(accepted_is_false: bool) -> i32 {
    i32::from(!accepted_is_false)
}

/// DisplayLease holder gate: 1 agent, 0 human, -1 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_lease_holder_code(holder: Option<String>) -> i32 {
    match holder.as_deref() {
        Some("agent") => 1,
        Some("human") => 0,
        _ => -1,
    }
}

/// DisplayObserveResult path default.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_display_path(path: Option<String>) -> String {
    path.unwrap_or_else(|| "/api/display/ws".into())
}

/// DisplayThumbnail.decode pre-gate: 1 may decode, 0 reject,
/// -1 decline non-ASCII (Dart UTF-16 length semantics stay Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_thumbnail_gate_code(data_url: Option<String>, max_bytes: i64) -> i32 {
    let Some(url) = data_url else {
        return 0;
    };
    if !url.is_ascii() {
        return -1;
    }
    let limit = max_bytes / 3 * 4 + 128;
    i32::from(url.starts_with("data:image/") && (url.len() as i64) <= limit)
}

/// DisplayThumbnail.decode byte-length gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_thumbnail_bytes_gate(len: i64, max_bytes: i64) -> i32 {
    i32::from(len > 0 && len <= max_bytes)
}

/// Bot RPC error mapping: 0 unsupported, 1 denied, 2 unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_rpc_error_code(code: Option<i64>) -> i32 {
    match code {
        Some(-32601) => 0,
        Some(401) | Some(403) => 1,
        _ => 2,
    }
}

/// profiles.* error mapping: ["0"] unsupported, ["1"] denied,
/// ["2", trimmed message] refusal, ["3"] unavailable, ["-1"] decline.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_profile_error_plan(code: Option<i64>, message: Option<String>) -> Vec<String> {
    match code {
        Some(-32601) => vec!["0".into()],
        Some(401) | Some(403) => vec!["1".into()],
        Some(_) => match message {
            Some(m) if !m.is_ascii() => decline(),
            Some(m) if !dart_trim_ascii(&m).is_empty() => {
                vec!["2".into(), dart_trim_ascii(&m).into()]
            }
            _ => vec!["3".into()],
        },
        None => vec!["3".into()],
    }
}

/// botProfileCreate model/provider pair: ["1", model, provider] when both
/// trim non-empty, ["0"] omit, ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_create_model_plan(model: String, provider: String) -> Vec<String> {
    if !model.is_ascii() || !provider.is_ascii() {
        return decline();
    }
    let model = dart_trim_ascii(&model);
    let provider = dart_trim_ascii(&provider);
    if model.is_empty() || provider.is_empty() {
        vec!["0".into()]
    } else {
        vec!["1".into(), model.into(), provider.into()]
    }
}

/// botSaveLook outcome: 0 persisted, 1 failed, 2 unsupported.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_look_save_code(applied: Option<bool>) -> i32 {
    match applied {
        Some(true) => 0,
        Some(false) => 1,
        None => 2,
    }
}

/// findCanonicalChat row match: ["1", trimmed id], ["0"] no match,
/// ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_canonical_match_plan(title: Option<String>, id: Option<String>) -> Vec<String> {
    if title.as_deref().is_some_and(|t| !t.is_ascii())
        || id.as_deref().is_some_and(|i| !i.is_ascii())
    {
        return decline();
    }
    let title_ok = title
        .as_deref()
        .is_some_and(|t| dart_trim_ascii(t) == "Bot Chat");
    if !title_ok {
        return vec!["0".into()];
    }
    match id.as_deref().map(dart_trim_ascii) {
        Some(t) if !t.is_empty() => plan1(t.into()),
        _ => vec!["0".into()],
    }
}

/// createCanonicalChat stored/runtime plan:
/// ["1", stored trimmed, needs_title_write, runtime raw],
/// ["0"] stored invalid, ["-1"] decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_canonical_stored_plan(
    stored: Option<String>,
    runtime: Option<String>,
) -> Vec<String> {
    if stored.as_deref().is_some_and(|s| !s.is_ascii())
        || runtime.as_deref().is_some_and(|r| !r.is_ascii())
    {
        return decline();
    }
    let Some(stored_raw) = stored.as_deref() else {
        return vec!["0".into()];
    };
    let stored_trimmed = dart_trim_ascii(stored_raw);
    if stored_trimmed.is_empty() {
        return vec!["0".into()];
    }
    let runtime_raw = runtime.as_deref().unwrap_or("");
    let needs_title = !dart_trim_ascii(runtime_raw).is_empty() && runtime_raw != stored_raw;
    vec![
        "1".into(),
        stored_trimmed.into(),
        if needs_title { "1" } else { "0" }.into(),
        runtime_raw.into(),
    ]
}

/// botRoutineAdd repeat gate: repeat present and positive.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_repeat_gate_code(repeat: Option<i64>) -> i32 {
    i32::from(repeat.is_some_and(|r| r > 0))
}

/// botRoutineAdd listed-job resolve match (id or name equals the reply).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_routine_resolve_code(job_id: String, name: String, job: String) -> i32 {
    i32::from(job_id == job || job == name)
}

/// watchDisplayInstall event plan: ["0"] ignore, ["1"] log line,
/// ["2", exit code] done (non-int code reads as 1, as the Dart original).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_install_event_plan(
    event_type: String,
    profile_key: Option<String>,
    event_key: Option<String>,
    code: Option<i64>,
) -> Vec<String> {
    if event_type != "display.install.log" && event_type != "display.install.done" {
        return vec!["0".into()];
    }
    if profile_key.is_some() && event_key != profile_key {
        return vec!["0".into()];
    }
    if event_type == "display.install.log" {
        vec!["1".into()]
    } else {
        vec!["2".into(), code.unwrap_or(1).to_string()]
    }
}

/// answerDisplayInstallSudo key gate (any profile when null).
#[flutter_rust_bridge::frb(sync)]
pub fn rb_sudo_gate_code(profile_key: Option<String>, event_key: Option<String>) -> i32 {
    i32::from(profile_key.is_none() || event_key == profile_key)
}

/// botProfileAvatarUrl gate: found, data present and decodable.
#[flutter_rust_bridge::frb(sync)]
pub fn rb_avatar_gate_code(found: bool, has_data: bool, decode_ok: bool) -> i32 {
    i32::from(found && has_data && decode_ok)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kanban_decisions() {
        assert_eq!(rk_active_count(2, 3), 5);
        assert_eq!(
            rk_board_identity_plan(None, None),
            ["1", "default", "default"]
        );
        assert_eq!(
            rk_board_identity_plan(Some(" ops ".into()), Some(" ".into())),
            ["1", "ops", "ops"]
        );
        assert_eq!(
            rk_board_identity_plan(Some("café".into()), None),
            ["-1"]
        );
        assert_eq!(rk_clean_plan(Some(" ada ".into())), ["1", "ada"]);
        assert_eq!(rk_clean_plan(Some("  ".into())), ["0"]);
        assert_eq!(rk_clean_plan(None), ["0"]);
        assert_eq!(
            rk_clean_list_plan(vec![" a ".into(), "".into(), "b".into()]),
            ["1", "a", "b"]
        );
        assert_eq!(rk_archived_code(false, "archived".into()), 1);
        assert_eq!(rk_archived_code(false, "done".into()), 0);
        let order = rk_snapshot_order_plan(vec![
            "custom".into(),
            "ready".into(),
            "custom".into(),
        ]);
        assert_eq!(order.len(), 10);
        assert_eq!(order[8], "custom");
        assert_eq!(order[9], "custom");
        assert_eq!(
            rk_snapshot_active_count(
                vec!["running".into(), "todo".into(), "ready".into()],
                vec![2, 9, 3]
            ),
            5
        );
        assert_eq!(
            rk_prefs_scope_plan("c1".into(), Some(" ops ".into())),
            ["1", "kanban.v1.c1.ops"]
        );
        assert_eq!(
            rk_prefs_scope_plan("c1".into(), None),
            ["1", "kanban.v1.c1.default"]
        );
        assert_eq!(
            rk_pinned_plan(vec!["a".into()], "b".into(), true),
            ["a", "b"]
        );
        assert_eq!(
            rk_pinned_plan(vec!["a".into(), "b".into()], "a".into(), false),
            ["b"]
        );
        assert_eq!(
            rk_move_pinned_plan(
                vec!["a".into(), "b".into(), "c".into()],
                "a".into(),
                "c".into()
            ),
            ["1", "b", "c", "a"]
        );
        assert_eq!(
            rk_move_pinned_plan(vec!["a".into()], "a".into(), "x".into()),
            ["0"]
        );
        assert_eq!(rk_current_board_plan(None), ["1", "default"]);
        assert_eq!(rk_current_board_plan(Some(" ".into())), ["1", ""]);
        assert_eq!(rk_spawned_count(true, 4), 4);
        assert_eq!(rk_spawned_count(false, 4), 0);
        assert_eq!(
            rk_child_ids_plan(vec!["a".into(), "".into(), "b".into()]),
            ["1", "a", "b"]
        );
        assert_eq!(rk_events_gate_code(true, true), 1);
        assert_eq!(rk_events_gate_code(false, true), 0);
        assert_eq!(rk_nonempty_gate_code(Some("x".into())), 1);
        assert_eq!(rk_nonempty_gate_code(Some(String::new())), 0);
        assert_eq!(rk_null_or(None, "scratch".into()), "scratch");
        assert_eq!(rk_null_or(Some(String::new()), "scratch".into()), "");
    }

    #[test]
    fn bot_decisions() {
        assert_eq!(rb_handle("default".into()), "hermes");
        assert_eq!(rb_handle("ada".into()), "ada");
        assert_eq!(
            rb_title_plan(Some(" Boss ".into()), "Ada".into(), "ada".into()),
            ["1", "Boss"]
        );
        assert_eq!(
            rb_title_plan(None, "ada".into(), "ada".into()),
            ["1", "ada"]
        );
        assert_eq!(rb_activity_value(Some(5000.0), 2.0), 5000.0);
        assert_eq!(rb_activity_value(None, 2.0), 2000.0);
        assert_eq!(rb_last_active(3.0, 5.0), 5.0);
        assert_eq!(rb_activity_pick_code(true, true, 5.0, 5.0), 0);
        assert_eq!(rb_activity_pick_code(true, true, 4.0, 5.0), 1);
        assert_eq!(rb_activity_pick_code(false, false, 0.0, 0.0), 1);
        assert_eq!(rb_look_revision(false, Some(3)), -1);
        assert_eq!(rb_look_revision(true, Some(-2)), 0);
        assert_eq!(rb_look_revision(true, Some(3)), 3);
        assert_eq!(
            rb_desktop_name_plan(None, "".into(), "research_buddy-2".into()),
            ["1", "Research Buddy 2"]
        );
        assert_eq!(
            rb_desktop_name_plan(None, "".into(), " default ".into()),
            ["1", "Hermes"]
        );
        assert_eq!(
            rb_desktop_name_plan(None, " Ada ".into(), "ada".into()),
            ["1", "Ada"]
        );
        assert_eq!(
            rb_filter_needle_plan(" @Ada ".into()),
            ["1", "ada"]
        );
        assert_eq!(
            rb_filter_match_code(vec!["Research".into()], "search".into()),
            1
        );
        assert_eq!(
            rb_filter_match_code(vec!["café".into()], "caf".into()),
            -1
        );
        assert_eq!(
            rb_identity_plan(" Ada ".into(), "".into()),
            ["1", "Ada", ""]
        );
        assert_eq!(
            rb_failed_keys(
                vec!["a".into(), "b".into()],
                vec![true, false]
            ),
            ["b"]
        );
        assert_eq!(
            rb_configured_plan(true, None, true, true),
            ["1", "1", "", "1"]
        );
        assert_eq!(
            rb_routine_split_plan(" [bot:Ada_1] Morning brief ".into()),
            ["1", "ada_1", "Morning brief"]
        );
        assert_eq!(
            rb_routine_split_plan("[bot:] nope".into()),
            ["1", "", "[bot:] nope"]
        );
        assert_eq!(
            rb_routine_split_plan("plain job".into()),
            ["1", "", "plain job"]
        );
        assert_eq!(rb_routine_enabled_code(false, "paused".into()), 0);
        assert_eq!(rb_routine_enabled_code(false, "active".into()), 1);
        assert_eq!(
            rb_legacy_code(
                "You are running the scheduled routine \"x\"".into(),
                "ada".into()
            ),
            1
        );
        assert_eq!(
            rb_member_title("".into(), "@ada".into(), "ada".into()),
            "@ada"
        );
        assert_eq!(rb_nonempty_or(Some(String::new()), "ada".into()), "ada");
        assert_eq!(rb_max_log(None), 500);
        assert_eq!(rb_send_accepted_code(false), 1);
        assert_eq!(rb_lease_holder_code(Some("agent".into())), 1);
        assert_eq!(rb_lease_holder_code(Some("robot".into())), -1);
        assert_eq!(rb_display_path(None), "/api/display/ws");
        assert_eq!(
            rb_thumbnail_gate_code(Some("data:image/jpeg;base64,AAAA".into()), 1024),
            1
        );
        assert_eq!(
            rb_thumbnail_gate_code(Some("https://x/y".into()), 1024),
            0
        );
        assert_eq!(rb_thumbnail_bytes_gate(0, 10), 0);
        assert_eq!(rb_rpc_error_code(Some(-32601)), 0);
        assert_eq!(rb_rpc_error_code(Some(403)), 1);
        assert_eq!(rb_rpc_error_code(Some(500)), 2);
        assert_eq!(
            rb_profile_error_plan(Some(400), Some(" nope ".into())),
            ["2", "nope"]
        );
        assert_eq!(rb_profile_error_plan(Some(401), None), ["1"]);
        assert_eq!(
            rb_create_model_plan(" m ".into(), " p ".into()),
            ["1", "m", "p"]
        );
        assert_eq!(rb_create_model_plan("m".into(), " ".into()), ["0"]);
        assert_eq!(rb_look_save_code(Some(true)), 0);
        assert_eq!(rb_look_save_code(None), 2);
        assert_eq!(
            rb_canonical_match_plan(Some(" Bot Chat ".into()), Some(" s1 ".into())),
            ["1", "s1"]
        );
        assert_eq!(
            rb_canonical_stored_plan(Some(" s1 ".into()), Some("r1".into())),
            ["1", "s1", "1", "r1"]
        );
        assert_eq!(rb_canonical_stored_plan(Some(" ".into()), None), ["0"]);
        assert_eq!(rb_repeat_gate_code(Some(3)), 1);
        assert_eq!(rb_repeat_gate_code(Some(0)), 0);
        assert_eq!(
            rb_routine_resolve_code("j1".into(), "Job".into(), "Job".into()),
            1
        );
        assert_eq!(
            rb_install_event_plan(
                "display.install.done".into(),
                Some("k".into()),
                Some("k".into()),
                None
            ),
            ["2", "1"]
        );
        assert_eq!(
            rb_install_event_plan(
                "display.install.log".into(),
                Some("k".into()),
                Some("other".into()),
                None
            ),
            ["0"]
        );
        assert_eq!(rb_sudo_gate_code(None, Some("k".into())), 1);
        assert_eq!(rb_avatar_gate_code(true, true, false), 0);
    }
}
