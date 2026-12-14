//! Workspace path and git review validators, ported from
//! `isSafeWorkspacePath` / `normalizeWorkspaceCwd` / `_canonicalPath` in
//! `lib/core/services/remote_workspace.dart` and `_gitRelative` /
//! `_gitBranch` / `_gitStatus` / `_commitMessage` /
//! `draftGitCommitMessage` in `lib/core/services/workspace_git.dart`.
//!
//! Pure string decisions only: binding, transport, file permission and
//! every git action stay Dart. Length limits count UTF-16 code units,
//! matching Dart `String.length`, and trimming uses Dart's whitespace
//! set, not Rust's.

fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

/// Dart `String.trim` whitespace set.
fn is_dart_space(c: char) -> bool {
    matches!(
        c,
        '\u{0009}'..='\u{000d}'
            | '\u{0020}'
            | '\u{00a0}'
            | '\u{1680}'
            | '\u{2000}'..='\u{200a}'
            | '\u{2028}'
            | '\u{2029}'
            | '\u{202f}'
            | '\u{205f}'
            | '\u{3000}'
            | '\u{feff}'
    )
}

fn dart_trim(text: &str) -> &str {
    text.trim_matches(is_dart_space)
}

fn has_control(text: &str) -> bool {
    text.chars().any(|c| (c as u32) <= 0x1f || c == '\u{7f}')
}

fn drive_prefix(path: &str) -> bool {
    let bytes = path.as_bytes();
    bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/')
}

fn canonical_path(path: &str) -> bool {
    if path.is_empty() || dart_trim(path) != path || has_control(path) {
        return false;
    }
    // Dart also rejects %XX escapes anywhere in the path.
    let bytes = path.as_bytes();
    for i in 0..bytes.len().saturating_sub(2) {
        if bytes[i] == b'%'
            && bytes[i + 1].is_ascii_hexdigit()
            && bytes[i + 2].is_ascii_hexdigit()
        {
            return false;
        }
    }
    let drive = drive_prefix(path);
    let unc = path.starts_with("\\\\");
    if !drive && !unc && !path.starts_with('/') {
        return false;
    }
    if path.starts_with("//") || path.starts_with("\\\\?\\") || path.starts_with("\\\\.\\") {
        return false;
    }
    let components: Vec<&str> = if drive || unc {
        path.split(['\\', '/']).collect()
    } else {
        path.split('/').collect()
    };
    if unc && (components.len() < 4 || components[2].is_empty() || components[3].is_empty()) {
        return false;
    }
    let rest = &components[if unc { 2 } else { 1 }..];
    if rest.len() == 1 && rest[0].is_empty() {
        return true;
    }
    rest.iter()
        .all(|part| !part.is_empty() && *part != "." && *part != "..")
}

fn reserved_windows_name(segment: &str) -> bool {
    let lower = segment.to_ascii_lowercase();
    let stem = lower.split('.').next().unwrap_or("");
    // Dart regex is ^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$):
    // the reserved word must be the whole segment or end at a dot.
    let whole_or_dot = lower.len() == stem.len() || lower.as_bytes().get(stem.len()) == Some(&b'.');
    if !whole_or_dot {
        return false;
    }
    matches!(stem, "con" | "prn" | "aux" | "nul")
        || (stem.len() == 4
            && (stem.starts_with("com") || stem.starts_with("lpt"))
            && stem.as_bytes()[3].is_ascii_digit()
            && stem.as_bytes()[3] != b'0')
}

/// Port of `isSafeWorkspacePath`: literal host-native absolute paths only,
/// never URLs, network-device names, escaped separators, or Windows
/// alternate streams.
#[flutter_rust_bridge::frb(sync)]
pub fn is_safe_workspace_path(path: String) -> bool {
    if !canonical_path(&path) || path.starts_with("\\\\") || path.contains('%') {
        return false;
    }
    let windows = !path.starts_with('/');
    let rest = if windows {
        // Canonical + not UNC + not POSIX means a drive prefix, all ASCII.
        &path[3..]
    } else {
        &path[1..]
    };
    if !windows && rest.contains('\\') {
        return false;
    }
    if rest.contains(':') {
        return false;
    }
    rest.split(['/', '\\']).all(|segment| {
        dart_trim(segment) == segment
            && (!windows || (!segment.ends_with('.') && !reserved_windows_name(segment)))
    })
}

/// Port of `normalizeWorkspaceCwd`: one trailing separator is the same
/// directory; anything else stays untouched.
#[flutter_rust_bridge::frb(sync)]
pub fn normalize_workspace_cwd(path: String) -> String {
    if utf16_len(&path) > 1 && (path.ends_with('/') || path.ends_with('\\')) {
        let stripped = &path[..path.len() - 1];
        if !stripped.ends_with(':') && !stripped.ends_with('\\') {
            return stripped.to_string();
        }
    }
    path
}

/// Port of `_gitRelative`: a repository-relative path Git can return.
#[flutter_rust_bridge::frb(sync)]
pub fn git_relative_ok(file: String) -> bool {
    git_relative(&file)
}

fn git_relative(file: &str) -> bool {
    if file.is_empty() || utf16_len(file) > 1024 {
        return false;
    }
    if file.starts_with('/') || file.starts_with('\\') {
        return false;
    }
    if drive_prefix(file) {
        return false;
    }
    if has_control(file) {
        return false;
    }
    let mut parts: Vec<&str> = file.split(['/', '\\']).collect();
    if parts.last().is_some_and(|part| part.is_empty()) {
        parts.pop();
    }
    if parts.is_empty() {
        return false;
    }
    parts
        .iter()
        .all(|part| !part.is_empty() && *part != "." && *part != "..")
}

/// Port of `_gitBranch`: `git check-ref-format` rules, including `@`
/// inside a name.
#[flutter_rust_bridge::frb(sync)]
pub fn git_branch_ok(name: String) -> bool {
    if name.is_empty() || utf16_len(&name) > 200 || name == "@" {
        return false;
    }
    if name.starts_with('/')
        || name.ends_with('/')
        || name.ends_with('.')
        || name.contains("..")
        || name.contains("//")
        || name.contains("@{")
        || name.contains('\\')
    {
        return false;
    }
    if name.chars().any(|c| {
        (c as u32) <= 0x20 || c == '\u{7f}' || matches!(c, '~' | '^' | ':' | '?' | '*' | '[')
    }) {
        return false;
    }
    name.split('/').all(|part| {
        !part.is_empty() && !part.starts_with('.') && !part.ends_with(".lock")
    })
}

/// Port of `_gitStatus`: known porcelain letters pass, any other single
/// ASCII letter is shown as `changed`, anything else is not a row.
#[flutter_rust_bridge::frb(sync)]
pub fn git_status_shown(status: String) -> Option<String> {
    const KNOWN: [&str; 8] = ["M", "A", "D", "R", "C", "T", "U", "?"];
    if KNOWN.contains(&status.as_str()) {
        return Some(status);
    }
    let bytes = status.as_bytes();
    if bytes.len() == 1 && bytes[0].is_ascii_alphabetic() {
        return Some("changed".to_string());
    }
    None
}

/// Port of `_commitMessage`.
#[flutter_rust_bridge::frb(sync)]
pub fn commit_message_ok(message: String) -> bool {
    let trimmed = dart_trim(&message);
    if trimmed.is_empty() || utf16_len(trimmed) > 2000 {
        return false;
    }
    !trimmed.chars().any(|c| {
        matches!(c as u32, 0x00..=0x08 | 0x0b | 0x0c | 0x0e..=0x1f | 0x7f)
    })
}

/// Port of `draftGitCommitMessage`: a commit subject drafted from the
/// paths in a diff; no model is called.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_git_commit_message(diff: String, avoid: String) -> String {
    let mut files: Vec<String> = Vec::new();
    for line in diff.split('\n') {
        let mut path: Option<&str> = None;
        if let Some(rest) = line.strip_prefix("diff --git ") {
            if let Some(mark) = rest.rfind(" b/") {
                path = Some(dart_trim(&rest[mark + 3..]));
            }
        } else if line.starts_with("#   ") && !line.starts_with("#   ...") {
            path = Some(dart_trim(&line[4..]));
        }
        if let Some(path) = path {
            if git_relative(path) && !files.iter().any(|file| file == path) {
                files.push(path.to_string());
            }
        }
    }
    if files.is_empty() {
        return String::new();
    }
    let summary = if files.len() == 1 {
        format!("Update {}", files[0])
    } else {
        format!(
            "Update {} files\n\n{}",
            files.len(),
            files[..files.len().min(12)].join("\n")
        )
    };
    if summary == dart_trim(&avoid) {
        format!("{summary}\n")
    } else {
        summary
    }
}

// ---- wg_/rw_: workspace_git.dart + remote_workspace.dart plans ----
// Flag/code/count only: paths, ids, profiles, branch names, sha and text
// never cross; Dart computes equality/trim/regex/is-checks guarded in
// HEAD order. -1 declines to the verbatim Dart fallback.
macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}
plan!(
    /// 0 no-op (same sha), else 1 + evict count. Cap 8: remove first,
    /// evict while order length >= cap, then add. Declines impossible
    /// lengths (order never exceeds cap; present implies non-empty).
    wg_turn_memory_remember(same_sha: bool, present: bool, order_len: i64) {
        if !(0..=8).contains(&order_len) { return -1; }
        if present && order_len == 0 { return -1; }
        if same_sha { return 0; }
        let after_remove = order_len - i64::from(present);
        let evict = if after_remove >= 8 { after_remove - 7 } else { 0 };
        1 + evict
    }
);
plan!(
    /// 0 fail unbound, 1 bound cwd usable. Guarded: safe only with cwd.
    wg_bound_cwd(has_cwd: bool, cwd_safe: bool) {
        if cwd_safe && !has_cwd { return -1; }
        i64::from(has_cwd && cwd_safe)
    }
);
plan!(
    /// 0 fail unbound, 1 host git ok. A null binding backend passes.
    wg_require_host(backend_is_map: bool, active_local: bool, binding_backend_null: bool, binding_backend_local: bool) {
        if active_local && !backend_is_map { return -1; }
        if binding_backend_local && binding_backend_null { return -1; }
        i64::from(backend_is_map && active_local && (binding_backend_null || binding_backend_local))
    }
);
plan!(
    /// 0 omit row, 1 keep row, 2 keep then omit (status not shown).
    /// Guarded flags in HEAD order; a bad row never fails the read.
    wg_review_file_gate(is_map: bool, path_ok: bool, added_ok: bool, removed_ok: bool, status_is_string: bool, staged_is_bool: bool, status_shown: bool) {
        let row_ok = is_map && path_ok && added_ok && removed_ok && status_is_string && staged_is_bool;
        if status_shown && !row_ok { return -1; }
        if !row_ok { 0 } else if status_shown { 1 } else { 2 }
    }
);
plan!(
    /// Scope 0 uncommitted, 1 branch, 2 lastTurn; decline outside.
    /// 0 ok, 1 fail invalid. Guarded: base_sha_ok only with a base.
    wg_scope_base_gate(scope: i64, has_base: bool, base_sha_ok: bool) {
        if !(0..=2).contains(&scope) { return -1; }
        if base_sha_ok && !has_base { return -1; }
        if scope == 2 { i64::from(!(has_base && base_sha_ok)) } else { i64::from(has_base) }
    }
);
plan!(
    /// 0 ok, 1 fail invalid (list result / reported base).
    wg_list_gate(is_map: bool, files_is_list: bool, reported_null: bool, reported_ok: bool) {
        if files_is_list && !is_map { return -1; }
        if reported_ok && reported_null { return -1; }
        i64::from(!(is_map && files_is_list && (reported_null || reported_ok)))
    }
);
plan!(
    /// Phase 0 pre (file checked before scope/base), 1 result.
    /// 0 ok, 1 fail invalid.
    wg_diff_gate(phase: i64, file_ok: bool, scope: i64, has_base: bool, base_sha_ok: bool, is_map: bool, diff_is_string: bool) {
        if !(0..=1).contains(&phase) { return -1; }
        if phase == 0 {
            if is_map || diff_is_string { return -1; }
            if !(0..=2).contains(&scope) { return -1; }
            if base_sha_ok && !has_base { return -1; }
            if !file_ok { return 1; }
            if scope == 2 { return i64::from(!(has_base && base_sha_ok)); }
            return i64::from(has_base);
        }
        if file_ok || has_base || base_sha_ok || scope != 0 { return -1; }
        if diff_is_string && !is_map { return -1; }
        i64::from(!(is_map && diff_is_string))
    }
);
plan!(
    /// 0 ok with pr url, 1 fail invalid, 2 ok without pr (pr null).
    wg_ship_gate(is_map: bool, gh_ready_is_bool: bool, pr_null: bool, pr_ok: bool) {
        if gh_ready_is_bool && !is_map { return -1; }
        if pr_ok && pr_null { return -1; }
        if !(is_map && gh_ready_is_bool) { 1 } else if pr_null { 2 } else if pr_ok { 0 } else { 1 }
    }
);
plan!(
    /// 0 ok, 1 fail invalid (worktree/branch/base rows envelope).
    wg_rows_gate(is_map: bool, rows_is_list: bool) {
        if rows_is_list && !is_map { return -1; }
        i64::from(!(is_map && rows_is_list))
    }
);
plan!(
    /// Phase 0 message gate (0 ok, 1 fail invalid), phase 1 staged pick
    /// (0 stage reviewed first, 1 commit directly), phase 2 post-stage
    /// confirm (0 ok, 1 throw changed).
    wg_commit_reviewed_gate(phase: i64, message_ok: bool, any_staged: bool, omitted_positive: bool, length_matches: bool, all_staged_listed: bool) {
        match phase {
            0 => {
                if any_staged || omitted_positive || length_matches || all_staged_listed { return -1; }
                i64::from(!message_ok)
            }
            1 => {
                if message_ok || omitted_positive || length_matches || all_staged_listed { return -1; }
                i64::from(any_staged)
            }
            2 => {
                if message_ok || any_staged { return -1; }
                i64::from(omitted_positive || !length_matches || !all_staged_listed)
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 proceed to re-read, 1 throw incomplete, 2 throw changed (empty),
    /// 3 throw untrackedFolder. Order: omitted, empty, folder.
    wg_require_reviewed_pre(omitted_positive: bool, files_empty: bool, any_folder: bool) {
        if omitted_positive { 1 } else if files_empty { 2 } else if any_folder { 3 } else { 0 }
    }
);
plan!(
    /// 0 match, 1 throw incomplete (now omitted), 2 throw changed.
    wg_require_reviewed_match(now_omitted_positive: bool, before_len_matches: bool, after_len_matches: bool, lengths_equal: bool, contains_all: bool) {
        if now_omitted_positive { return 1; }
        i64::from(!(before_len_matches && after_len_matches && lengths_equal && contains_all)) * 2
    }
);
plan!(
    /// Phase 0 ship pick: 0 fail denied (ghReady first), 1 return prUrl,
    /// 2 create. Phase 1 result: 0 ok, 1 fail invalid.
    wg_create_pr_gate(phase: i64, gh_ready: bool, has_pr_url: bool, is_map: bool, url_ok: bool) {
        match phase {
            0 => {
                if is_map || url_ok { return -1; }
                if !gh_ready { 0 } else if has_pr_url { 1 } else { 2 }
            }
            1 => {
                if gh_ready || has_pr_url { return -1; }
                if url_ok && !is_map { return -1; }
                i64::from(!(is_map && url_ok))
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 ok, 1 fail invalid. Existing branch is exclusive; branch checks
    /// guarded in HEAD order (existing, then name, branch, base).
    wg_worktree_add_gate(has_existing: bool, has_name: bool, has_branch: bool, has_base: bool, existing_ok: bool, name_ok: bool, branch_ok: bool, base_ok: bool) {
        if existing_ok && !has_existing { return -1; }
        if name_ok && !has_name { return -1; }
        if branch_ok && !has_branch { return -1; }
        if base_ok && !has_base { return -1; }
        if has_existing {
            return i64::from(has_name || has_branch || has_base || !existing_ok);
        }
        i64::from((has_name && !name_ok) || (has_branch && !branch_ok) || (has_base && !base_ok))
    }
);
plan!(
    /// 0 ok, 1 fail invalid.
    wg_worktree_add_result(is_map: bool, path_ok: bool, branch_ok: bool, root_ok: bool) {
        if (path_ok || branch_ok || root_ok) && !is_map { return -1; }
        i64::from(!(is_map && path_ok && branch_ok && root_ok))
    }
);
plan!(
    /// Phase 0 path gate (0 ok, 1 fail invalid), phase 1 known gate
    /// (0 ok, 1 fail mismatch).
    wg_worktree_remove_gate(phase: i64, path_safe: bool, equals_canonical: bool, known_non_main: bool) {
        match phase {
            0 => {
                if known_non_main { return -1; }
                i64::from(!path_safe || equals_canonical)
            }
            1 => {
                if path_safe || equals_canonical { return -1; }
                i64::from(!known_non_main)
            }
            _ => -1,
        }
    }
);
plan!(
    /// Phase 0 branch gate, phase 1 result gate. 0 ok, 1 fail invalid.
    wg_switch_gate(phase: i64, branch_ok: bool, is_map: bool, branch_matches: bool) {
        match phase {
            0 => {
                if is_map || branch_matches { return -1; }
                i64::from(!branch_ok)
            }
            1 => {
                if branch_ok { return -1; }
                if branch_matches && !is_map { return -1; }
                i64::from(!(is_map && branch_matches))
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 fail invalid (file/message/op), 1 file fields, 2 commit fields,
    /// 3 push (no fields). File/message validation runs before op pick.
    wg_mutate_plan(has_file: bool, file_ok: bool, has_message: bool, message_ok: bool, is_file_op: bool, is_commit: bool, is_push: bool) {
        if file_ok && !has_file { return -1; }
        if message_ok && !has_message { return -1; }
        let ops = i64::from(is_file_op) + i64::from(is_commit) + i64::from(is_push);
        if ops > 1 { return -1; }
        if has_file && !file_ok { return 0; }
        if has_message && !message_ok { return 0; }
        if is_file_op { 1 } else if is_commit { 2 } else if is_push { 3 } else { 0 }
    }
);
plan!(
    /// Op kind 0 return raw (create-pr/add/switch), 1 worktree-remove
    /// (removed matches), 2 ok-true ops. 0 ok, 1 fail invalid.
    wg_post_result(op_kind: i64, is_map: bool, removed_matches: bool, ok_true: bool) {
        if !(0..=2).contains(&op_kind) { return -1; }
        if removed_matches && !is_map { return -1; }
        if ok_true && !is_map { return -1; }
        match op_kind {
            0 => 0,
            1 => i64::from(!(is_map && removed_matches)),
            _ => i64::from(!(is_map && ok_true)),
        }
    }
);
plan!(
    /// 0 omit row, 1 keep worktree row.
    wg_worktree_row(is_map: bool, path_ok: bool, branch_null: bool, branch_ok: bool, flags_are_bool: bool) {
        if (path_ok || flags_are_bool) && !is_map { return -1; }
        if branch_ok && branch_null { return -1; }
        i64::from(is_map && path_ok && (branch_null || branch_ok) && flags_are_bool)
    }
);
plan!(
    /// 0 omit row, 1 keep branch row.
    wg_branch_row(is_map: bool, name_ok: bool, flags_are_bool: bool, worktree_null: bool, worktree_ok: bool) {
        if (name_ok || flags_are_bool) && !is_map { return -1; }
        if worktree_ok && worktree_null { return -1; }
        i64::from(is_map && name_ok && flags_are_bool && (worktree_null || worktree_ok))
    }
);
plan!(
    /// 0 omit row, 1 keep base-branch row.
    wg_base_row(is_map: bool, name_ok: bool, flags_are_bool: bool) {
        if (name_ok || flags_are_bool) && !is_map { return -1; }
        i64::from(is_map && name_ok && flags_are_bool)
    }
);
plan!(
    /// 0 profile null, 1 trimmed profile. Guarded trim flag.
    rw_owner_profile_pick(has_profile: bool, trim_empty: bool) {
        if trim_empty && !has_profile { return -1; }
        i64::from(has_profile && !trim_empty)
    }
);
plan!(
    /// 0 cannot, 1 can open host terminal. Guarded secure check.
    rw_can_host_terminal(base_url_equal: bool, secure_origin: bool) {
        if secure_origin && !base_url_equal { return -1; }
        i64::from(base_url_equal && secure_origin)
    }
);
plan!(
    /// Mask bit0 copy releases (not closed), bit1 return null (no pending).
    /// Dart starts releases before setting _closed, whatever the mask.
    rw_owner_close_mask(closed: bool, releases_empty: bool) {
        i64::from(!closed) | (i64::from(closed || releases_empty) << 1)
    }
);
plan!(
    /// 0 current, 1 fail stale.
    rw_owner_check(closed: bool, account_current: bool) {
        i64::from(closed || !account_current)
    }
);
plan!(
    /// 0 ok, 1 fail stale (owner first, then pane), 2 fail mismatch.
    rw_adopt_route_gate(owner_stale: bool, pane_closed: bool, mismatch: bool) {
        if owner_stale || pane_closed { 1 } else if mismatch { 2 } else { 0 }
    }
);
plan!(
    /// 0 ok, 1 fail unavailable. Guarded cwd checks.
    rw_adopt_reply_gate(has_error: bool, cwd_is_string: bool, cwd_safe: bool) {
        if cwd_safe && !cwd_is_string { return -1; }
        i64::from(has_error || !cwd_is_string || !cwd_safe)
    }
);
plan!(
    /// 0 ok, 1 fail mismatch, 2 fail insecure. Mismatch wins; the secure
    /// flag is guarded behind a passing mismatch check.
    rw_bind_route_gate(mismatch: bool, secure_origin: bool) {
        if secure_origin && mismatch { return -1; }
        if mismatch { 1 } else if !secure_origin { 2 } else { 0 }
    }
);
plan!(
    /// 0 ok, 1 fail invalid, 2 fail unbound. Invalid checked first.
    rw_bind_id_gate(has_id: bool, id_invalid: bool, has_expected_cwd: bool) {
        if id_invalid && !has_id { return -1; }
        if has_id && id_invalid { 1 } else if !has_id && has_expected_cwd { 2 } else { 0 }
    }
);
plan!(
    /// 0 ok, 1 fail stale (check first), 2 fail mismatch (socket base).
    rw_bind_socket_gate(stale: bool, base_url_equal: bool) {
        if base_url_equal && stale { return -1; }
        if stale { 1 } else if !base_url_equal { 2 } else { 0 }
    }
);
plan!(
    /// 0 ok, 1 fail mismatch, 2 fail invalid (cwd). Guarded flags; the
    /// generation cast stays Dart after this gate.
    rw_read_row_gate(is_map: bool, id_matches: bool, profile_is_string: bool, profile_empty: bool, route_profile_mismatch: bool, cwd_null: bool, cwd_ok: bool) {
        if (id_matches || profile_is_string) && !is_map { return -1; }
        if profile_empty && !profile_is_string { return -1; }
        if cwd_ok && cwd_null { return -1; }
        if !(is_map && id_matches && profile_is_string && !profile_empty && !route_profile_mismatch) { 1 }
        else if cwd_null || cwd_ok { 0 } else { 2 }
    }
);
plan!(
    /// 0 current, 1 fail stale, 2 fail mismatch.
    rw_target_current(owner_stale: bool, has_id: bool, binding_identical: bool, has_binding: bool, profile_mismatch: bool, cwd_mismatch: bool) {
        if binding_identical && !has_id { return -1; }
        if (profile_mismatch || cwd_mismatch) && !has_binding { return -1; }
        if owner_stale || (has_id && !binding_identical) { 1 }
        else if profile_mismatch || cwd_mismatch { 2 } else { 0 }
    }
);
plan!(
    /// 0 keep observing, 1 fire invalidation and deactivate. Guarded:
    /// is_current only evaluated while active.
    rw_observe_invalidation(active: bool, is_current: bool) {
        if is_current && !active { return -1; }
        i64::from(active && !is_current)
    }
);
plan!(
    /// Phase 0 row gate (0 read row, 1 fail unbound), phase 1 compare
    /// (0 ok, 1 fail mismatch).
    rw_verify_session(phase: i64, has_row: bool, row_equal: bool) {
        match phase {
            0 => {
                if row_equal { return -1; }
                i64::from(!has_row)
            }
            1 => {
                if has_row { return -1; }
                i64::from(!row_equal)
            }
            _ => -1,
        }
    }
);
plan!(
    /// Phase 0 pre-send (0 send, 1 fail mismatch on profile key), phase 1
    /// error reply (0 no error, 1 unsupported, 2 denied, 3 unavailable),
    /// phase 2 result (0 ok, 1 fail invalid).
    rw_rpc_gate(phase: i64, has_profile_key: bool, has_error: bool, missing_rpc: bool, denied_code: bool, result_is_map: bool) {
        match phase {
            0 => {
                if has_error || missing_rpc || denied_code || result_is_map { return -1; }
                i64::from(has_profile_key)
            }
            1 => {
                if has_profile_key || result_is_map { return -1; }
                if (missing_rpc || denied_code) && !has_error { return -1; }
                if !has_error { 0 } else if missing_rpc { 1 } else if denied_code { 2 } else { 3 }
            }
            2 => {
                if has_profile_key || has_error || missing_rpc || denied_code { return -1; }
                i64::from(!result_is_map)
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 not missing, 1 missing RPC method. A present code decides: only
    /// -32601 is missing, any other code is false even if the message
    /// matches. Message flags guarded behind a null code.
    rw_missing_rpc(code_is_missing: bool, code_present: bool, message_method_not_found: bool, message_unknown_method: bool) {
        if code_is_missing && !code_present { return -1; }
        if (message_method_not_found || message_unknown_method) && code_present { return -1; }
        if code_is_missing { 1 } else if code_present { 0 }
        else { i64::from(message_method_not_found || message_unknown_method) }
    }
);
plan!(
    /// 0 plain, 1 verify session around operation, 2 fail unbound.
    rw_with_owner_mask(live: bool, session: bool, runtime_null: bool) {
        if runtime_null && !live { return -1; }
        if live && runtime_null { 2 } else if session || live { 1 } else { 0 }
    }
);
plan!(
    /// WorkspaceRead op 0..=7, decline outside. Mask bit0 session,
    /// bit1 live.
    rw_read_plan(op: i64) {
        if !(0..=7).contains(&op) { return -1; }
        match op { 2 => 1, 3 | 4 => 2, _ => 0 }
    }
);
plan!(
    /// Result validation per WorkspaceRead op 0..=7; 0 ok, 1 fail
    /// invalid (2 fail unbound for gitStatus preconditions). Guarded
    /// generic flags a/b/c follow each op's HEAD checks; gitStatus null
    /// is a valid result. Op 7 (host terminal ticket) is unvalidated.
    rw_read_result_gate(op: i64, a: bool, b: bool, c: bool) {
        if !(0..=7).contains(&op) { return -1; }
        match op {
            // profiles: a list, b every row map+name
            0 => { if b && !a { return -1; } i64::from(!(a && b)) }
            // defaultDirectory: a map, b cwd string, c canonical
            1 => { if b && !a { return -1; } if c && !b { return -1; } i64::from(!(a && b && c)) }
            // gitStatus: a result null (valid), b map+files+changed ok,
            // c unbound precondition (no cwd / non-local backend)
            2 => { if b && a { return -1; } if c { 2 } else { i64::from(!(a || b)) } }
            // pendingApprovals/processes: a field is list
            3 | 4 => i64::from(!a),
            // dashboardPlugins: a list, b every row map+name
            5 => { if b && !a { return -1; } i64::from(!(a && b)) }
            // terminalBackends: a map, b active string, c backends list
            6 => { if (b || c) && !a { return -1; } i64::from(!(a && b && c)) }
            _ => { if a || b || c { return -1; } 0 }
        }
    }
);
plan!(
    /// Error mapping for _guard: 0 rethrow, 1 denied, 2 unsupported,
    /// 3 invalid, 4 unavailable. Guarded status flags.
    rw_guard_map(is_workspace_or_kanban: bool, is_dashboard_http: bool, denied_status: bool, unsupported_status: bool, is_format_or_type: bool) {
        if (denied_status || unsupported_status) && !is_dashboard_http { return -1; }
        if denied_status && unsupported_status { return -1; }
        if is_workspace_or_kanban { 0 }
        else if denied_status { 1 }
        else if unsupported_status { 2 }
        else if is_format_or_type { 3 }
        else { 4 }
    }
);
// ---- rw_fleet_: remote_workspace_fleet.dart plans ----
// Flag/code/count only: ids, names, titles, labels, versions, addresses
// and session text never cross; Dart computes equality/regex/trim/Uri
// flags in HEAD order. -1 declines impossible guarded combos, which the
// Dart wrapper throws as PlanError (fail-loud, no Dart twin fallback).
plan!(
    /// 0 ok, 1 fail invalid. Length is Dart UTF-16 units, max inclusive.
    rw_fleet_text(is_string: bool, len: i64, max: i64, has_control: bool) {
        if len < 0 || max <= 0 { return -1; }
        if has_control && !is_string { return -1; }
        if !is_string && len != 0 { return -1; }
        i64::from(!is_string || len == 0 || len > max || has_control)
    }
);
plan!(
    /// 0 ok, 1 fail invalid. Fleet ids cap at 256 like _fleetText default.
    rw_fleet_id(is_string: bool, len: i64, has_control: bool, pattern_ok: bool) {
        if len < 0 { return -1; }
        if (has_control || pattern_ok) && !is_string { return -1; }
        if !is_string && len != 0 { return -1; }
        i64::from(!is_string || len == 0 || len > 256 || has_control || !pattern_ok)
    }
);
plan!(
    /// Phase 0 list gate, 1 row-is-map gate, 2 duplicate-id gate.
    /// 0 ok, 1 fail invalid. Row parse stays Dart between phases 1 and 2,
    /// preserving HEAD error order (parse error beats duplicate).
    rw_fleet_list(phase: i64, flag: bool) {
        match phase {
            0 | 1 => i64::from(!flag),
            2 => i64::from(flag),
            _ => -1,
        }
    }
);
plan!(
    /// 0 null address ok, 1 address ok, 2 fail insecure. Text validity
    /// (invalid) is decided by rw_fleet_text before this gate in Dart.
    rw_fleet_address(is_null: bool, url_null: bool, starts_https: bool, host_empty: bool, userinfo_empty: bool, authority_at: bool, has_query: bool, has_fragment: bool, has_backslash: bool, has_percent: bool, dot_segment: bool) {
        if is_null {
            if url_null || starts_https || host_empty || userinfo_empty || authority_at
                || has_query || has_fragment || has_backslash || has_percent || dot_segment {
                return -1;
            }
            return 0;
        }
        if url_null || !starts_https || host_empty || !userinfo_empty || authority_at
            || has_query || has_fragment || has_backslash || has_percent || dot_segment {
            2
        } else {
            1
        }
    }
);
plan!(
    /// Phase 0 health (0 ok, 1 fail unavailable), phase 1 access state
    /// (0 ok, 1 fail invalid; state codes 0..4 enumerated, 5 other).
    rw_fleet_diag(phase: i64, a: bool, b: bool, state_code: i64) {
        match phase {
            0 => {
                if state_code != 5 { return -1; }
                if b && !a { return -1; }
                i64::from(!(a && b))
            }
            1 => {
                if !(0..=5).contains(&state_code) { return -1; }
                if b && !a { return -1; }
                if state_code < 5 && !(a && b) { return -1; }
                i64::from(!(a && b) || state_code == 5)
            }
            _ => -1,
        }
    }
);
plan!(
    /// Phase 0 diagnostics HTTP: 403 -> 0 host-only, 404 -> 1 no-admin,
    /// else 2 rethrow. Phase 1 cloud HTTP: 409 -> 0 fail denied, else
    /// 1 rethrow.
    rw_fleet_http(phase: i64, status: i64) {
        match phase {
            0 => match status { 403 => 0, 404 => 1, _ => 2 },
            1 => i64::from(status != 409),
            _ => -1,
        }
    }
);
plan!(
    /// 0 fail invalid, 1 eligible, 2 not eligible.
    rw_fleet_update_check(is_map: bool, can_is_bool: bool, upd_is_bool: bool, install_git: bool, can_apply: bool, update_available: bool) {
        if (can_is_bool || upd_is_bool || install_git) && !is_map { return -1; }
        if can_apply && !can_is_bool { return -1; }
        if update_available && !upd_is_bool { return -1; }
        if !(is_map && can_is_bool && upd_is_bool) { 0 }
        else if install_git && can_apply && update_available { 1 } else { 2 }
    }
);
plan!(
    /// 0 ok with action id, 1 ok without id, 2 fail denied.
    rw_fleet_update_reply(is_map: bool, ok_true: bool, name_match: bool, id_is_string: bool, id_pattern_ok: bool) {
        if (ok_true || name_match || id_is_string) && !is_map { return -1; }
        if id_pattern_ok && !id_is_string { return -1; }
        if !(is_map && ok_true && name_match) { 2 }
        else if id_is_string && id_pattern_ok { 0 } else { 1 }
    }
);
plan!(
    /// 0 proceed to outcome, 1 awaiting matching receipt, 2 fail invalid.
    rw_fleet_outcome_gate(is_map: bool, name_match: bool, receipt_is_map: bool, receipt_match: bool) {
        if (name_match || receipt_is_map) && !is_map { return -1; }
        if receipt_match && !receipt_is_map { return -1; }
        if !(is_map && name_match) { 2 }
        else if receipt_is_map && receipt_match { 0 } else { 1 }
    }
);
plan!(
    /// Outcome 0 success, 1 partial, 2 failed, 3 refused, 4 other.
    /// Label 0 updated+follow-up, 1 updated, 2 partially, 3 failed,
    /// 4 refused, 5 not confirmed.
    rw_fleet_outcome_label(outcome_code: i64, followups_nonempty: bool) {
        if !(0..=4).contains(&outcome_code) { return -1; }
        if followups_nonempty && outcome_code != 0 { return -1; }
        match outcome_code {
            0 => i64::from(!followups_nonempty),
            1 => 2,
            2 => 3,
            3 => 4,
            _ => 5,
        }
    }
);
plan!(
    /// 0 ok, 1 fail invalid (empty/oversize text), 2 fail unavailable
    /// (status codes 0..4 known, 5 unknown). Text itself stays Dart.
    rw_fleet_submit(trim_empty: bool, len: i64, status_code: i64) {
        if len < 0 || !(0..=5).contains(&status_code) { return -1; }
        if trim_empty || len > 65536 { 1 }
        else if status_code == 5 { 2 } else { 0 }
    }
);
plan!(
    /// 0 fail invalid, 1 org choices, 2 fail mismatch, 3 agents.
    /// Org row parse (invalid) stays Dart before this gate.
    rw_fleet_cloud(is_map: bool, needs_org: bool, org_present: bool, org_id_given: bool, org_match: bool) {
        if (needs_org || org_present) && !is_map { return -1; }
        if org_present && needs_org { return -1; }
        if org_match && !(org_id_given && org_present) { return -1; }
        if !is_map { 0 }
        else if needs_org { 1 }
        else if org_id_given && !org_match { 2 } else { 3 }
    }
);
plan!(
    /// Phase 0 offset gate (0 ok, 1 fail invalid, before the request),
    /// phase 1 envelope (0 ok, 1 fail unavailable).
    rw_fleet_sessions(phase: i64, a: bool, b: bool, c: bool, d: bool) {
        match phase {
            0 => {
                if b || c || d { return -1; }
                i64::from(a)
            }
            1 => {
                if (b || c || d) && !a { return -1; }
                i64::from(!(a && b && c) || d)
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 use title, 1 use id as title, 2 fail mismatch (profile first).
    rw_fleet_session_row(profile_mismatch: bool, title_empty: bool) {
        if profile_mismatch { 2 } else { i64::from(title_empty) }
    }
);
plan!(
    /// 0 ok, 1 fail invalid. Entry/id parse stays Dart before this gate.
    rw_fleet_registry(is_map: bool, primary_in: bool, last_in: bool) {
        if (primary_in || last_in) && !is_map { return -1; }
        i64::from(!(is_map && primary_in && last_in))
    }
);
plan!(
    /// Phase 0 reviewed row contained (0 send, 1 fail mismatch),
    /// phase 1 reply (0 ok, 1 fail invalid), phase 2 readback
    /// (0 ok, 1 fail mismatch).
    rw_fleet_primary(phase: i64, a: bool, b: bool) {
        match phase {
            0 => {
                if b { return -1; }
                i64::from(!a)
            }
            1 => {
                if b && !a { return -1; }
                i64::from(!(a && b))
            }
            2 => i64::from(!(a && b)),
            _ => -1,
        }
    }
);
plan!(
    /// Direction codes 0 null, 1 rtl, 2 ltr, 3 other.
    /// 0 auto, 1 rtl, 2 ltr, 3 fail invalid.
    rw_fleet_direction(is_map: bool, exists_is_bool: bool, revision_is_int: bool, values_is_map: bool, dir_code: i64) {
        if !(0..=3).contains(&dir_code) { return -1; }
        if (exists_is_bool || revision_is_int || values_is_map) && !is_map { return -1; }
        if dir_code < 3 && !values_is_map { return -1; }
        if !(is_map && exists_is_bool && revision_is_int && values_is_map) { 3 }
        else { dir_code }
    }
);
plan!(
    /// Phase 0/1 exact match gate (0 ok, 1 fail mismatch): install id,
    /// direction readback. Phase 2 reviewed update (0 send, 1 mismatch).
    rw_fleet_gate(phase: i64, a: bool, b: bool) {
        match phase {
            0 | 1 => {
                if b { return -1; }
                i64::from(!a)
            }
            2 => i64::from(!(a && b)),
            _ => -1,
        }
    }
);

#[cfg(test)]
mod tests_fleet {
    use super::*;

    #[test]
    fn fleet_text_id_address() {
        assert_eq!(rw_fleet_text(true, 3, 256, false), 0);
        assert_eq!(rw_fleet_text(true, 0, 256, false), 1);
        assert_eq!(rw_fleet_text(true, 257, 256, false), 1);
        assert_eq!(rw_fleet_text(false, 0, 256, false), 1);
        assert_eq!(rw_fleet_text(true, 3, 256, true), 1);
        assert_eq!(rw_fleet_text(false, 3, 256, false), -1);
        assert_eq!(rw_fleet_id(true, 8, false, true), 0);
        assert_eq!(rw_fleet_id(true, 8, false, false), 1);
        assert_eq!(rw_fleet_id(true, 257, false, true), 1);
        assert_eq!(
            rw_fleet_address(false, false, true, false, true, false, false, false, false, false, false),
            1
        );
        assert_eq!(
            rw_fleet_address(true, false, false, false, false, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            rw_fleet_address(false, false, false, false, true, false, false, false, false, false, false),
            2
        );
        assert_eq!(
            rw_fleet_address(false, false, true, false, true, false, true, false, false, false, false),
            2
        );
    }

    #[test]
    fn fleet_gates() {
        assert_eq!(rw_fleet_list(0, true), 0);
        assert_eq!(rw_fleet_list(2, true), 1);
        assert_eq!(rw_fleet_diag(0, true, true, 5), 0);
        assert_eq!(rw_fleet_diag(1, true, true, 1), 0);
        assert_eq!(rw_fleet_diag(1, true, true, 5), 1);
        assert_eq!(rw_fleet_http(0, 403), 0);
        assert_eq!(rw_fleet_http(0, 500), 2);
        assert_eq!(rw_fleet_http(1, 409), 0);
        assert_eq!(rw_fleet_update_check(true, true, true, true, true, true), 1);
        assert_eq!(rw_fleet_update_check(true, true, true, false, true, true), 2);
        assert_eq!(rw_fleet_update_check(true, false, true, true, false, true), 0);
        assert_eq!(rw_fleet_update_reply(true, true, true, true, true), 0);
        assert_eq!(rw_fleet_update_reply(true, true, true, false, false), 1);
        assert_eq!(rw_fleet_outcome_gate(true, true, false, false), 1);
        assert_eq!(rw_fleet_outcome_label(0, true), 0);
        assert_eq!(rw_fleet_outcome_label(0, false), 1);
        assert_eq!(rw_fleet_outcome_label(4, false), 5);
        assert_eq!(rw_fleet_submit(false, 10, 0), 0);
        assert_eq!(rw_fleet_submit(true, 3, 5), 1);
        assert_eq!(rw_fleet_submit(false, 65537, 5), 1);
        assert_eq!(rw_fleet_submit(false, 10, 5), 2);
        assert_eq!(rw_fleet_cloud(true, true, false, false, false), 1);
        assert_eq!(rw_fleet_cloud(true, false, true, true, false), 2);
        assert_eq!(rw_fleet_cloud(true, false, false, false, false), 3);
        assert_eq!(rw_fleet_sessions(0, true, false, false, false), 1);
        assert_eq!(rw_fleet_sessions(1, true, true, true, false), 0);
        assert_eq!(rw_fleet_sessions(1, true, true, true, true), 1);
        assert_eq!(rw_fleet_session_row(true, true), 2);
        assert_eq!(rw_fleet_registry(true, true, false), 1);
        assert_eq!(rw_fleet_primary(0, false, false), 1);
        assert_eq!(rw_fleet_direction(true, true, true, true, 0), 0);
        assert_eq!(rw_fleet_direction(true, true, true, true, 3), 3);
        assert_eq!(rw_fleet_gate(2, true, false), 1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn safe_workspace_paths() {
        for ok in [
            "/home/user/project",
            "/",
            "/home/user/my project",
            "C:\\Users\\me\\project",
            "C:/Users/me",
            "D:\\",
            "/home/user/.hidden",
        ] {
            assert!(is_safe_workspace_path(ok.to_string()), "{ok}");
        }
        for bad in [
            "",
            "relative/path",
            "/home/../etc",
            "/home/./etc",
            "/home//etc",
            "//server/share",
            "\\\\server\\share",
            "\\\\?\\C:\\x",
            "/home/user/%2e%2e",
            "/home/user/100%",
            "/home/user/a:b",
            "/home/user\\back",
            "C:\\Users\\CON",
            "C:\\Users\\con.txt",
            "C:\\Users\\com1",
            "C:\\Users\\lpt9.log",
            "C:\\Users\\name.",
            "C:\\Users\\ spaced",
            "/home/user/trailing ",
            " /home/user",
            "/home/user/\u{feff}",
        ] {
            assert!(!is_safe_workspace_path(bad.to_string()), "{bad:?}");
        }
        // Not reserved: longer stems and com0/lpt0 pass Dart's regex.
        assert!(is_safe_workspace_path("C:\\Users\\console".into()));
        assert!(is_safe_workspace_path("C:\\Users\\com0".into()));
        assert!(is_safe_workspace_path("C:\\Users\\com10".into()));
    }

    #[test]
    fn normalize_cwd() {
        assert_eq!(normalize_workspace_cwd("/a/b/".into()), "/a/b");
        assert_eq!(normalize_workspace_cwd("/".into()), "/");
        assert_eq!(normalize_workspace_cwd("C:\\".into()), "C:\\");
        assert_eq!(normalize_workspace_cwd("/a/b".into()), "/a/b");
        assert_eq!(normalize_workspace_cwd("/a//".into()), "/a/");
    }

    #[test]
    fn git_validators() {
        for ok in ["main", "feature/x-1", "a@b", "release/1.2"] {
            assert!(git_branch_ok(ok.into()), "{ok}");
        }
        for bad in [
            "",
            "@",
            "/main",
            "main/",
            "main.",
            "a..b",
            "a//b",
            "a@{b",
            "a\\b",
            "a b",
            "a~b",
            ".hidden",
            "x/.hidden",
            "x.lock",
            "x/y.lock",
        ] {
            assert!(!git_branch_ok(bad.into()), "{bad}");
        }
        assert_eq!(git_status_shown("M".into()).as_deref(), Some("M"));
        assert_eq!(git_status_shown("?".into()).as_deref(), Some("?"));
        assert_eq!(git_status_shown("Z".into()).as_deref(), Some("changed"));
        assert_eq!(git_status_shown("MM".into()), None);
        assert_eq!(git_status_shown("".into()), None);
        assert_eq!(git_status_shown("1".into()), None);

        assert!(commit_message_ok("fix: thing\n\nbody".into()));
        assert!(!commit_message_ok("   ".into()));
        assert!(!commit_message_ok("bad\u{0007}bell".into()));
        assert!(commit_message_ok("tab\tok".into()));
    }

    #[test]
    fn draft_message_golden() {
        // Golden case from test/turn_changed_files_test.dart.
        let diff = "\ndiff --git a/src/app.dart b/src/app.dart\n--- a/src/app.dart\n+++ b/src/app.dart\n+line\n# New (untracked) files:\n#   notes.txt\n";
        assert_eq!(
            draft_git_commit_message(diff.into(), String::new()),
            "Update 2 files\n\nsrc/app.dart\nnotes.txt"
        );
        assert!(draft_git_commit_message(
            diff.into(),
            "Update 2 files\n\nsrc/app.dart\nnotes.txt".into()
        )
        .ends_with('\n'));
        assert_eq!(
            draft_git_commit_message("no paths here".into(), String::new()),
            ""
        );
        assert_eq!(
            draft_git_commit_message(
                "diff --git a/x.txt b/x.txt\n".into(),
                String::new()
            ),
            "Update x.txt"
        );
        // Unsafe paths in a diff are not drafted.
        assert_eq!(
            draft_git_commit_message(
                "diff --git a/../evil b/../evil\n".into(),
                String::new()
            ),
            ""
        );
    }
}
#[cfg(test)]
mod tests_wg_rw {
    use super::*;
    fn b(m: u32, i: u32) -> bool { m >> i & 1 == 1 }
    #[test]
    fn wg_truth_tables() {
        for same in [false, true] { for present in [false, true] { for len in -1..10i64 {
            let exp = if !(0..=8).contains(&len) || (present && len == 0) { -1 }
                else if same { 0 } else { let a = len - i64::from(present); 1 + if a >= 8 { a - 7 } else { 0 } };
            assert_eq!(wg_turn_memory_remember(same, present, len), exp);
        } } }
        for m in 0..128u32 {
            let v: Vec<bool> = (0..7).map(|i| b(m, i)).collect();
            let row_ok = v[..6].iter().all(|x| *x);
            assert_eq!(wg_review_file_gate(v[0], v[1], v[2], v[3], v[4], v[5], v[6]),
                if v[6] && !row_ok { -1 } else if !row_ok { 0 } else if v[6] { 1 } else { 2 }, "{m}");
        }
        for scope in -1..4i64 { for m in 0..4u32 {
            let (has, ok) = (b(m, 0), b(m, 1));
            let exp = if !(0..=2).contains(&scope) || (ok && !has) { -1 }
                else if scope == 2 { i64::from(!(has && ok)) } else { i64::from(has) };
            assert_eq!(wg_scope_base_gate(scope, has, ok), exp);
        } }
        for m in 0..16u32 {
            let v: Vec<bool> = (0..4).map(|i| b(m, i)).collect();
            assert_eq!(wg_list_gate(v[0], v[1], v[2], v[3]),
                if (v[1] && !v[0]) || (v[3] && v[2]) { -1 } else { i64::from(!(v[0] && v[1] && (v[2] || v[3]))) });
            assert_eq!(wg_ship_gate(v[0], v[1], v[2], v[3]),
                if (v[1] && !v[0]) || (v[3] && v[2]) { -1 }
                else if !(v[0] && v[1]) { 1 } else if v[2] { 2 } else if v[3] { 0 } else { 1 });
            assert_eq!(wg_worktree_add_result(v[0], v[1], v[2], v[3]),
                if (v[1] || v[2] || v[3]) && !v[0] { -1 } else { i64::from(!(v[0] && v[1] && v[2] && v[3])) });
        }
        for m in 0..4u32 {
            assert_eq!(wg_bound_cwd(b(m, 0), b(m, 1)), if b(m, 1) && !b(m, 0) { -1 } else { i64::from(b(m, 0) && b(m, 1)) });
            assert_eq!(wg_rows_gate(b(m, 0), b(m, 1)), if b(m, 1) && !b(m, 0) { -1 } else { i64::from(!(b(m, 0) && b(m, 1))) });
            assert_eq!(wg_base_row(b(m, 0), b(m, 1), b(m, 0)), if b(m, 1) && !b(m, 0) { -1 } else { i64::from(b(m, 0) && b(m, 1)) });
        }
        for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            assert_eq!(wg_require_reviewed_pre(v[0], v[1], v[2]),
                if v[0] { 1 } else if v[1] { 2 } else if v[2] { 3 } else { 0 });
        }
        for m in 0..32u32 {
            let v: Vec<bool> = (0..5).map(|i| b(m, i)).collect();
            assert_eq!(wg_require_reviewed_match(v[0], v[1], v[2], v[3], v[4]),
                if v[0] { 1 } else { i64::from(!(v[1] && v[2] && v[3] && v[4])) * 2 });
            assert_eq!(wg_worktree_row(v[0], v[1], v[2], v[3], v[4]),
                if ((v[1] || v[4]) && !v[0]) || (v[3] && v[2]) { -1 }
                else { i64::from(v[0] && v[1] && (v[2] || v[3]) && v[4]) });
            assert_eq!(wg_branch_row(v[0], v[1], v[2], v[3], v[4]),
                if ((v[1] || v[2]) && !v[0]) || (v[4] && v[3]) { -1 }
                else { i64::from(v[0] && v[1] && v[2] && (v[3] || v[4])) });
        }
        for m in 0..256u32 {
            let v: Vec<bool> = (0..8).map(|i| b(m, i)).collect();
            let impossible = (v[4] && !v[0]) || (v[5] && !v[1]) || (v[6] && !v[2]) || (v[7] && !v[3]);
            let exp = if impossible { -1 }
                else if v[0] { i64::from(v[1] || v[2] || v[3] || !v[4]) }
                else { i64::from((v[1] && !v[5]) || (v[2] && !v[6]) || (v[3] && !v[7])) };
            assert_eq!(wg_worktree_add_gate(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]), exp, "{m}");
        }
        for m in 0..128u32 {
            let v: Vec<bool> = (0..7).map(|i| b(m, i)).collect();
            let ops = i64::from(v[4]) + i64::from(v[5]) + i64::from(v[6]);
            let exp = if (v[1] && !v[0]) || (v[3] && !v[2]) || ops > 1 { -1 }
                else if (v[0] && !v[1]) || (v[2] && !v[3]) { 0 }
                else if v[4] { 1 } else if v[5] { 2 } else if v[6] { 3 } else { 0 };
            assert_eq!(wg_mutate_plan(v[0], v[1], v[2], v[3], v[4], v[5], v[6]), exp, "{m}");
        }
        // Phase gates: exhaustive over their flag sets per phase.
        for phase in -1..4i64 { for m in 0..32u32 {
            let v: Vec<bool> = (0..5).map(|i| b(m, i)).collect();
            let _ = wg_commit_reviewed_gate(phase, v[0], v[1], v[2], v[3], v[4]);
            let _ = wg_create_pr_gate(phase, v[0], v[1], v[2], v[3]);
            let _ = wg_worktree_remove_gate(phase, v[0], v[1], v[2]);
            let _ = wg_switch_gate(phase, v[0], v[1], v[2]);
            let _ = wg_diff_gate(phase, v[0], i64::from(v[1]), v[2], v[3], v[4], v[0]);
        } }
        assert_eq!(wg_commit_reviewed_gate(0, false, false, false, false, false), 1);
        assert_eq!(wg_commit_reviewed_gate(1, false, true, false, false, false), 1);
        assert_eq!(wg_commit_reviewed_gate(2, false, false, false, true, true), 0);
        assert_eq!(wg_create_pr_gate(0, false, true, false, false), 0);
        assert_eq!(wg_create_pr_gate(0, true, true, false, false), 1);
        assert_eq!(wg_diff_gate(0, false, 2, true, true, false, false), 1);
        assert_eq!(wg_worktree_remove_gate(1, false, false, false), 1);
        assert_eq!(wg_switch_gate(1, false, true, false), 1);
        for kind in -1..4i64 { for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            let exp = if !(0..=2).contains(&kind) || ((v[1] || v[2]) && !v[0]) { -1 }
                else { match kind { 0 => 0, 1 => i64::from(!(v[0] && v[1])), _ => i64::from(!(v[0] && v[2])) } };
            assert_eq!(wg_post_result(kind, v[0], v[1], v[2]), exp);
        } }
        for m in 0..16u32 {
            let v: Vec<bool> = (0..4).map(|i| b(m, i)).collect();
            assert_eq!(wg_require_host(v[0], v[1], v[2], v[3]),
                if (v[1] && !v[0]) || (v[3] && v[2]) { -1 }
                else { i64::from(v[0] && v[1] && (v[2] || v[3])) });
        }
    }
    #[test]
    fn rw_truth_tables() {
        for m in 0..64u32 {
            let v: Vec<bool> = (0..6).map(|i| b(m, i)).collect();
            assert_eq!(rw_target_current(v[0], v[1], v[2], v[3], v[4], v[5]),
                if (v[2] && !v[1]) || ((v[4] || v[5]) && !v[3]) { -1 }
                else if v[0] || (v[1] && !v[2]) { 1 }
                else if v[4] || v[5] { 2 } else { 0 }, "{m}");
            assert_eq!(rw_rpc_gate(1, false, v[0], v[1], v[2], false),
                if (v[1] || v[2]) && !v[0] { -1 }
                else if !v[0] { 0 } else if v[1] { 1 } else if v[2] { 2 } else { 3 });
        }
        for m in 0..16u32 {
            let v: Vec<bool> = (0..4).map(|i| b(m, i)).collect();
            assert_eq!(rw_missing_rpc(v[0], v[1], v[2], v[3]),
                if (v[0] && !v[1]) || ((v[2] || v[3]) && v[1]) { -1 }
                else if v[0] { 1 } else if v[1] { 0 } else { i64::from(v[2] || v[3]) });
            assert_eq!(rw_guard_map(v[0], v[1], v[2], v[3], v[0]),
                if ((v[2] || v[3]) && !v[1]) || (v[2] && v[3]) { -1 }
                else if v[0] { 0 } else if v[2] { 1 } else if v[3] { 2 } else { 4 });
        }
        for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            assert_eq!(rw_adopt_route_gate(v[0], v[1], v[2]),
                if v[0] || v[1] { 1 } else if v[2] { 2 } else { 0 });
            assert_eq!(rw_adopt_reply_gate(v[0], v[1], v[2]),
                if v[2] && !v[1] { -1 } else { i64::from(v[0] || !v[1] || !v[2]) });
            assert_eq!(rw_bind_id_gate(v[0], v[1], v[2]),
                if v[1] && !v[0] { -1 } else if v[0] && v[1] { 1 }
                else if !v[0] && v[2] { 2 } else { 0 });
            assert_eq!(rw_with_owner_mask(v[0], v[1], v[2]),
                if v[2] && !v[0] { -1 } else if v[0] && v[2] { 2 }
                else if v[1] || v[0] { 1 } else { 0 });
        }
        for m in 0..4u32 {
            let (a, c) = (b(m, 0), b(m, 1));
            assert_eq!(rw_owner_profile_pick(a, c), if c && !a { -1 } else { i64::from(a && !c) });
            assert_eq!(rw_can_host_terminal(a, c), if c && !a { -1 } else { i64::from(a && c) });
            assert_eq!(rw_owner_close_mask(a, c), i64::from(!a) | (i64::from(a || c) << 1));
            assert_eq!(rw_owner_check(a, c), i64::from(a || !c));
            assert_eq!(rw_bind_route_gate(a, c), if c && a { -1 } else if a { 1 } else if !c { 2 } else { 0 });
            assert_eq!(rw_bind_socket_gate(a, c), if c && a { -1 } else if a { 1 } else if !c { 2 } else { 0 });
            assert_eq!(rw_observe_invalidation(a, c), if c && !a { -1 } else { i64::from(a && !c) });
        }
        for m in 0..128u32 {
            let v: Vec<bool> = (0..7).map(|i| b(m, i)).collect();
            let impossible = ((v[1] || v[2]) && !v[0]) || (v[3] && !v[2]) || (v[6] && v[5]);
            let exp = if impossible { -1 }
                else if !(v[0] && v[1] && v[2] && !v[3] && !v[4]) { 1 }
                else if v[5] || v[6] { 0 } else { 2 };
            assert_eq!(rw_read_row_gate(v[0], v[1], v[2], v[3], v[4], v[5], v[6]), exp, "{m}");
        }
        for op in -1..9i64 {
            assert_eq!(rw_read_plan(op), if !(0..=7).contains(&op) { -1 } else { match op { 2 => 1, 3 | 4 => 2, _ => 0 } });
            for m in 0..8u32 {
                let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
                let got = rw_read_result_gate(op, v[0], v[1], v[2]);
                if !(0..=7).contains(&op) { assert_eq!(got, -1); }
                else if op == 2 && v[0] && !v[2] { assert_eq!(got, if v[1] { -1 } else { 0 }); }
                else if op == 7 { assert_eq!(got, if v.iter().any(|x| *x) { -1 } else { 0 }); }
            }
        }
        assert_eq!(rw_verify_session(0, false, false), 1);
        assert_eq!(rw_verify_session(1, false, false), 1);
        assert_eq!(rw_rpc_gate(0, true, false, false, false, false), 1);
        assert_eq!(rw_rpc_gate(2, false, false, false, false, false), 1);
    }
}

