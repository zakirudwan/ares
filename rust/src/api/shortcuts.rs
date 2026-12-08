//! Keyboard shortcut chord and plan decisions.
//! Dart keeps the key table objects, preferences, labels and the original
//! implementations as fallback.

const SUPPORTED_KEYS: &[&str] = &[
    "keyA", "keyB", "keyC", "keyD", "keyE", "keyF", "keyG", "keyH", "keyI",
    "keyJ", "keyK", "keyL", "keyM", "keyN", "keyO", "keyP", "keyQ", "keyR",
    "keyS", "keyT", "keyU", "keyV", "keyW", "keyX", "keyY", "keyZ", "digit0",
    "digit1", "digit2", "digit3", "digit4", "digit5", "digit6", "digit7",
    "digit8", "digit9", "comma", "period", "slash", "semicolon",
    "quoteSingle", "backslash", "minus", "equal", "bracketLeft",
    "bracketRight", "backquote", "enter", "space", "escape", "tab",
    "arrowLeft", "arrowRight", "arrowUp", "arrowDown", "home", "end",
    "pageUp", "pageDown", "insert", "delete",
];

const DEFAULTS: &[&str] = &[
    "meta+keyK",
    "meta+keyN",
    "meta+keyF",
    "meta+comma",
    "meta+digit1",
    "meta+digit2",
    "meta+digit3",
    "meta+digit4",
];

#[derive(Clone, PartialEq, Eq)]
struct Chord {
    meta: bool,
    ctrl: bool,
    shift: bool,
    alt: bool,
    key: String,
}

impl Chord {
    fn serialize(&self) -> String {
        shortcut_serialize(self.meta, self.ctrl, self.shift, self.alt, self.key.clone())
    }
}

type Binding = (usize, Chord, i32);

fn parse_chord(raw: &str) -> Option<Chord> {
    let parts: Vec<&str> = raw.split('+').filter(|p| !p.is_empty()).collect();
    if parts.is_empty() {
        return None;
    }
    let (mut meta, mut ctrl, mut shift, mut alt) = (false, false, false, false);
    let mut key: Option<&str> = None;
    for part in parts {
        match part {
            "meta" => meta = true,
            "control" | "ctrl" => ctrl = true,
            "shift" => shift = true,
            "alt" => alt = true,
            _ => {
                if key.is_some() {
                    return None;
                }
                key = Some(part);
            }
        }
    }
    let key = key?;
    if !SUPPORTED_KEYS.contains(&key) {
        return None;
    }
    Some(Chord {
        meta,
        ctrl,
        shift,
        alt,
        key: key.into(),
    })
}

/// 1 Ctrl twins are added, 0 not. Platform index follows TargetPlatform
/// order (android, fuchsia, iOS, linux, macOS, windows); macOS and iOS
/// never get twins.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_twins_code(platform_index: i32) -> i32 {
    i32::from(platform_index != 2 && platform_index != 4)
}

/// Parse plan: ["0"] unparseable, or ["1", meta, ctrl, shift, alt, key]
/// with flags as "0" or "1". Modifier order is normalized by the flags.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_parse_plan(raw: String) -> Vec<String> {
    match parse_chord(&raw) {
        None => vec!["0".into()],
        Some(chord) => vec![
            "1".into(),
            i32::from(chord.meta).to_string(),
            i32::from(chord.ctrl).to_string(),
            i32::from(chord.shift).to_string(),
            i32::from(chord.alt).to_string(),
            chord.key,
        ],
    }
}

/// Stable serialized chord, modifiers in meta, ctrl, shift, alt order.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_serialize(
    meta: bool,
    ctrl: bool,
    shift: bool,
    alt: bool,
    key_name: String,
) -> String {
    let mut parts: Vec<&str> = Vec::new();
    if meta {
        parts.push("meta");
    }
    if ctrl {
        parts.push("ctrl");
    }
    if shift {
        parts.push("shift");
    }
    if alt {
        parts.push("alt");
    }
    parts.push(&key_name);
    parts.join("+")
}

/// Human-friendly label for a canonical key name.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_format_key_name(key_name: String) -> String {
    if key_name.starts_with("key") && key_name.len() == 4 {
        return key_name[3..].to_uppercase();
    }
    if key_name.starts_with("digit") && key_name.len() == 6 {
        return key_name[5..].into();
    }
    match key_name.as_str() {
        "comma" => ",",
        "period" => ".",
        "slash" => "/",
        "semicolon" => ";",
        "quoteSingle" => "'",
        "backslash" => "\\",
        "minus" => "-",
        "equal" => "=",
        "bracketLeft" => "[",
        "bracketRight" => "]",
        "backquote" => "`",
        "enter" => "Enter",
        "space" => "Space",
        "escape" => "Esc",
        "tab" => "Tab",
        "arrowLeft" => "←",
        "arrowRight" => "→",
        "arrowUp" => "↑",
        "arrowDown" => "↓",
        "pageUp" => "PgUp",
        "pageDown" => "PgDn",
        "home" => "Home",
        "end" => "End",
        "insert" => "Ins",
        "delete" => "Del",
        _ => return key_name,
    }
    .into()
}

/// Human-readable chord badge. Modifier display order is meta, ctrl, alt,
/// shift, matching the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_format_chord(
    meta: bool,
    ctrl: bool,
    alt: bool,
    shift: bool,
    key_name: String,
    apple_symbols: bool,
) -> String {
    let mut parts: Vec<String> = Vec::new();
    if meta {
        parts.push(if apple_symbols { "⌘" } else { "Cmd/Ctrl" }.into());
    }
    if ctrl {
        parts.push(if apple_symbols { "⌃" } else { "Ctrl" }.into());
    }
    if alt {
        parts.push(if apple_symbols { "⌥" } else { "Alt" }.into());
    }
    if shift {
        parts.push(if apple_symbols { "⇧" } else { "Shift" }.into());
    }
    parts.push(shortcut_format_key_name(key_name));
    parts.join(if apple_symbols { " " } else { " + " })
}

/// 1 a text-editing chord (Cmd or Ctrl with C, V, X, Z, A or Y, no Alt).
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_text_editing_code(
    meta: bool,
    ctrl: bool,
    alt: bool,
    key_name: String,
) -> i32 {
    i32::from(
        (meta || ctrl)
            && !alt
            && matches!(
                key_name.as_str(),
                "keyC" | "keyV" | "keyX" | "keyZ" | "keyA" | "keyY"
            ),
    )
}

/// Default serialized chord for an action index in ShortcutAction order,
/// empty for an unknown index.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_default_raw(action_index: i32) -> String {
    usize::try_from(action_index)
        .ok()
        .and_then(|i| DEFAULTS.get(i))
        .map(|s| (*s).into())
        .unwrap_or_default()
}

/// Plan resolution over serialized chords. Input is one custom value per
/// action in ShortcutAction order, empty when absent. Output is
/// ["1", bindingCount, action, chord, kind, ..., conflictCount, first,
/// second, chord, ..., revertedCount, action, ...] with kind in
/// ShortcutBindingKind order, or ["-1"] decline on a ragged input.
#[flutter_rust_bridge::frb(sync)]
pub fn shortcut_plan_plan(custom: Vec<String>, twins: bool) -> Vec<String> {
    if custom.len() != DEFAULTS.len() {
        return vec!["-1".into()];
    }
    let defaults: Vec<Chord> = DEFAULTS.iter().filter_map(|d| parse_chord(d)).collect();
    let mut custom_chords: Vec<Option<Chord>> = Vec::new();
    for (i, raw) in custom.iter().enumerate() {
        let parsed = if raw.is_empty() {
            None
        } else {
            parse_chord(raw)
        };
        // Re-saving the default is not a customization: keep its Ctrl twin.
        custom_chords.push(parsed.filter(|p| *p != defaults[i]));
    }
    let mut reverted: Vec<bool> = vec![false; DEFAULTS.len()];
    let mut conflicts: Vec<(usize, usize, String)> = Vec::new();
    let mut seen: Vec<String> = Vec::new();

    // (action, chord, kind) with kind 0 primary, 1 ctrlTwin, 2 alias.
    let visible = |custom_chords: &[Option<Chord>], reverted: &[bool]| {
        let mut primary: Vec<Binding> = Vec::new();
        let mut twin_bindings: Vec<Binding> = Vec::new();
        for action in 0..DEFAULTS.len() {
            let customized = custom_chords[action].is_some() && !reverted[action];
            let chord = if customized {
                custom_chords[action].clone().unwrap()
            } else {
                defaults[action].clone()
            };
            if !customized && twins && chord.meta && !chord.ctrl {
                twin_bindings.push((
                    action,
                    Chord {
                        meta: false,
                        ctrl: true,
                        shift: chord.shift,
                        alt: chord.alt,
                        key: chord.key.clone(),
                    },
                    1,
                ));
            }
            primary.push((action, chord, 0));
        }
        primary.extend(twin_bindings);
        primary
    };

    let mut candidates = visible(&custom_chords, &reverted);
    for _round in 0..=DEFAULTS.len() {
        // Group by serialized chord, first-seen order like a Dart map.
        let mut groups: Vec<(String, Vec<Binding>)> = Vec::new();
        for binding in &candidates {
            let key = binding.1.serialize();
            match groups.iter_mut().find(|(k, _)| *k == key) {
                Some((_, group)) => group.push(binding.clone()),
                None => groups.push((key, vec![binding.clone()])),
            }
        }
        let mut changed = false;
        for (key, group) in &groups {
            let mut actions: Vec<usize> = Vec::new();
            for binding in group {
                if !actions.contains(&binding.0) {
                    actions.push(binding.0);
                }
            }
            if actions.len() < 2 {
                continue;
            }
            for other in &actions[1..] {
                let seen_key = format!("{}|{}|{}", actions[0], other, key);
                if !seen.contains(&seen_key) {
                    seen.push(seen_key);
                    conflicts.push((actions[0], *other, key.clone()));
                }
            }
            for action in &actions {
                if custom_chords[*action].is_some() && !reverted[*action] {
                    reverted[*action] = true;
                    changed = true;
                }
            }
        }
        if !changed {
            break;
        }
        candidates = visible(&custom_chords, &reverted);
    }

    let mut used: Vec<String> = Vec::new();
    let mut bindings: Vec<Binding> = Vec::new();
    for binding in candidates {
        let key = binding.1.serialize();
        if !used.contains(&key) {
            used.push(key);
            bindings.push(binding);
        }
    }
    // Search is action index 2; its Shift alias never conflicts.
    let search_customized = custom_chords[2].is_some() && !reverted[2];
    if !search_customized {
        let mut aliases = vec![Chord {
            meta: true,
            ctrl: false,
            shift: true,
            alt: false,
            key: "keyF".into(),
        }];
        if twins {
            aliases.push(Chord {
                meta: false,
                ctrl: true,
                shift: true,
                alt: false,
                key: "keyF".into(),
            });
        }
        for alias in aliases {
            let key = alias.serialize();
            if !used.contains(&key) {
                used.push(key);
                bindings.push((2, alias, 2));
            }
        }
    }

    let mut out: Vec<String> = vec!["1".into(), bindings.len().to_string()];
    for (action, chord, kind) in &bindings {
        out.push(action.to_string());
        out.push(chord.serialize());
        out.push(kind.to_string());
    }
    out.push(conflicts.len().to_string());
    for (first, second, chord) in &conflicts {
        out.push(first.to_string());
        out.push(second.to_string());
        out.push(chord.clone());
    }
    let reverted_actions: Vec<usize> = (0..DEFAULTS.len())
        .filter(|i| reverted[*i])
        .collect();
    out.push(reverted_actions.len().to_string());
    for action in reverted_actions {
        out.push(action.to_string());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chord_decisions() {
        assert_eq!(shortcut_twins_code(0), 1);
        assert_eq!(shortcut_twins_code(2), 0);
        assert_eq!(shortcut_twins_code(4), 0);
        assert_eq!(shortcut_twins_code(5), 1);
        assert_eq!(
            shortcut_parse_plan("shift+control+keyK".into()),
            ["1", "0", "1", "1", "0", "keyK"]
        );
        assert_eq!(shortcut_parse_plan("".into()), ["0"]);
        assert_eq!(shortcut_parse_plan("meta".into()), ["0"]);
        assert_eq!(shortcut_parse_plan("meta+keyK+keyN".into()), ["0"]);
        assert_eq!(shortcut_parse_plan("meta+key:123".into()), ["0"]);
        assert_eq!(shortcut_parse_plan("meta++keyK+".into())[0], "1");
        assert_eq!(
            shortcut_serialize(true, false, true, true, "keyK".into()),
            "meta+shift+alt+keyK"
        );
        assert_eq!(shortcut_format_key_name("keyK".into()), "K");
        assert_eq!(shortcut_format_key_name("digit1".into()), "1");
        assert_eq!(shortcut_format_key_name("arrowLeft".into()), "←");
        assert_eq!(shortcut_format_key_name("weird".into()), "weird");
        assert_eq!(
            shortcut_format_chord(true, false, false, true, "keyF".into(), false),
            "Cmd/Ctrl + Shift + F"
        );
        assert_eq!(
            shortcut_format_chord(true, false, false, true, "keyF".into(), true),
            "⌘ ⇧ F"
        );
        assert_eq!(
            shortcut_text_editing_code(true, false, false, "keyC".into()),
            1
        );
        assert_eq!(
            shortcut_text_editing_code(true, false, true, "keyC".into()),
            0
        );
        assert_eq!(
            shortcut_text_editing_code(false, false, false, "keyC".into()),
            0
        );
        assert_eq!(shortcut_default_raw(0), "meta+keyK");
        assert_eq!(shortcut_default_raw(99), "");
    }

    #[test]
    fn plan_decisions() {
        let empty = vec![String::new(); 8];
        let plan = shortcut_plan_plan(empty.clone(), true);
        // 8 primaries + 8 twins + 2 aliases, no conflicts, none reverted.
        assert_eq!(plan[1], "18");
        assert_eq!(plan[2 + 18 * 3], "0");
        assert_eq!(plan[3 + 18 * 3], "0");
        let plan = shortcut_plan_plan(empty, false);
        assert_eq!(plan[1], "9");
        // Custom newChat collides with commandPalette default: reverted.
        let mut custom = vec![String::new(); 8];
        custom[1] = "meta+keyK".into();
        let plan = shortcut_plan_plan(custom, false);
        assert_eq!(plan[1], "9");
        let conflict_at = 2 + 9 * 3;
        assert_eq!(plan[conflict_at], "1");
        assert_eq!(plan[conflict_at + 1], "0");
        assert_eq!(plan[conflict_at + 2], "1");
        assert_eq!(plan[conflict_at + 3], "meta+keyK");
        assert_eq!(plan[conflict_at + 4], "1");
        assert_eq!(plan[conflict_at + 5], "1");
        assert_eq!(shortcut_plan_plan(vec!["x".into()], true), ["-1"]);
    }
}
