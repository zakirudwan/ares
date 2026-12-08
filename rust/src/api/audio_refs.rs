//! Audio prompt `@file:` reference plan from
//! `lib/core/utils/audio_file_references.dart`.
//!
//! Dart keeps the original parser as fallback. Non-ASCII input and
//! paths with URI-ambiguous characters decline (`[""]`) so Dart
//! `Uri.tryParse` and Unicode trim semantics win.

fn is_dart_space(byte: u8) -> bool {
    matches!(byte, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r')
}

fn trim_dart(value: &str) -> &str {
    value.trim_matches(|c: char| c.is_ascii() && is_dart_space(c as u8))
}

fn scheme_of(path: &str) -> &str {
    let bytes = path.as_bytes();
    if bytes.is_empty() || !bytes[0].is_ascii_alphabetic() {
        return "";
    }
    for (index, byte) in bytes.iter().enumerate().skip(1) {
        if *byte == b':' {
            return &path[..index];
        }
        if !(byte.is_ascii_alphanumeric() || matches!(byte, b'+' | b'-' | b'.')) {
            return "";
        }
    }
    ""
}

fn is_windows_drive(path: &str) -> bool {
    let bytes = path.as_bytes();
    bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'/' || bytes[2] == b'\\')
}

fn is_audio_path(path: &str) -> bool {
    let filename = path.rsplit(['/', '\\']).next().unwrap_or(path);
    let Some(dot) = filename.rfind('.') else {
        return false;
    };
    let ext = filename[dot + 1..].to_ascii_lowercase();
    matches!(
        ext.as_str(),
        "mp3" | "m2a" | "aac" | "aif" | "aiff" | "caf" | "wma" | "wav" | "ogg" | "opus"
            | "m4a" | "flac"
    )
}

/// Dart `audioPromptFileRefs` plan: `[""]` declines to Dart,
/// otherwise the deduplicated audio paths in first-seen order.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_prompt_file_refs_plan(text: String) -> Vec<String> {
    if !text.is_ascii() {
        return vec![String::new()];
    }
    let mut refs: Vec<String> = Vec::new();
    for line in text.split('\n') {
        let rest = line.trim_start_matches(|c: char| c.is_ascii() && is_dart_space(c as u8));
        let Some(after) = rest.strip_prefix("@file:") else {
            continue;
        };
        // Dart regex needs a non-space first char after `@file:`.
        if after.is_empty() || is_dart_space(after.as_bytes()[0]) {
            continue;
        }
        let mut path = trim_dart(after);
        if path.len() > 1 && path.starts_with('`') && path.ends_with('`') {
            path = &path[1..path.len() - 1];
        }
        if path
            .bytes()
            .any(|b| matches!(b, b' ' | b'%' | b'?' | b'#' | b'[' | b']' | b'<' | b'>' | b'"' | b'^' | b'{' | b'}' | b'|'))
        {
            return vec![String::new()];
        }
        let scheme = scheme_of(path);
        if !scheme.is_empty() && !is_windows_drive(path) {
            continue;
        }
        if path.bytes().any(|b| b <= 0x1f || b == 0x7f) {
            continue;
        }
        if is_audio_path(path) && !refs.iter().any(|seen| seen == path) {
            refs.push(path.to_string());
        }
    }
    refs
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refs_match_dart() {
        assert_eq!(
            audio_prompt_file_refs_plan(
                "@file:`/gateway/clip.wav`\n@file:https://host/a.wav\n@file:file:///private/a.wav"
                    .into()
            ),
            vec!["/gateway/clip.wav".to_string()]
        );
        assert_eq!(
            audio_prompt_file_refs_plan("  @file:C:\\clips\\a.MP3\n@file:/x/b.txt\n@file:/x/a.flac\n@file:/x/a.flac".into()),
            vec!["C:\\clips\\a.MP3".to_string(), "/x/a.flac".to_string()]
        );
        assert_eq!(audio_prompt_file_refs_plan("no refs".into()), Vec::<String>::new());
        assert_eq!(
            audio_prompt_file_refs_plan("@file:/x/café.wav".into()),
            vec![String::new()]
        );
        assert_eq!(
            audio_prompt_file_refs_plan("@file:/x/my clip.wav".into()),
            vec![String::new()]
        );
    }
}
