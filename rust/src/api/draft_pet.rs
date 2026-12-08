//! Composer-draft key and petdex decisions. Dart keeps
//! SharedPreferences, JSON, file picking, image decoding, widgets and
//! originals as fallback. Draft text and secrets never cross into Rust;
//! only connection/session identifiers already used as storage keys do.

fn b64url_nopad(bytes: &[u8]) -> String {
    const T: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    let mut out = String::new();
    for chunk in bytes.chunks(3) {
        let b = [chunk[0], *chunk.get(1).unwrap_or(&0), *chunk.get(2).unwrap_or(&0)];
        let n = (u32::from(b[0]) << 16) | (u32::from(b[1]) << 8) | u32::from(b[2]);
        out.push(T[(n >> 18) as usize & 63] as char);
        out.push(T[(n >> 12) as usize & 63] as char);
        if chunk.len() > 1 {
            out.push(T[(n >> 6) as usize & 63] as char);
        }
        if chunk.len() > 2 {
            out.push(T[n as usize & 63] as char);
        }
    }
    out
}

/// Base connection id: everything before the first `::profile:` marker.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_base_connection(storage_id: String) -> String {
    match storage_id.find("::profile:") {
        Some(idx) => storage_id[..idx].to_string(),
        None => storage_id,
    }
}

/// Legacy owner key: prefix plus unpadded base64url of the UTF-8 base id.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_legacy_owner_key(base_id: String) -> String {
    format!(
        "composer_draft_legacy_owner.{}",
        b64url_nopad(base_id.as_bytes())
    )
}

/// Namespaced draft key for any prefix: unpadded base64url of
/// `connectionId`, NUL, `sessionId` in UTF-8, exactly as Dart encodes it.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_namespaced_key(prefix: String, connection_id: String, session_id: String) -> String {
    let mut bytes = connection_id.into_bytes();
    bytes.push(0);
    bytes.extend_from_slice(session_id.as_bytes());
    format!("{prefix}.{}", b64url_nopad(&bytes))
}

/// Alias key for a draft key. Empty declines (key too short for the Dart
/// substring) so the Dart original decides, including its throw.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_alias_key(key: String) -> String {
    // Dart: 'composer_draft_alias.${key.substring(_prefix.length + 1)}'
    // with _prefix = 'composer_draft' (14 chars), substring from 15.
    if key.len() < 15 || !key.is_char_boundary(15) {
        return String::new();
    }
    format!("composer_draft_alias.{}", &key[15..])
}

/// 1 when `id` is a client-only local draft key
/// (`local-draft/<lowercase uuid>`), exactly the Dart regex.
#[flutter_rust_bridge::frb(sync)]
pub fn draft_is_local_key(id: String) -> i32 {
    let Some(rest) = id.strip_prefix("local-draft/") else {
        return 0;
    };
    let groups = [8usize, 4, 4, 4, 12];
    let parts: Vec<&str> = rest.split('-').collect();
    if parts.len() != groups.len() {
        return 0;
    }
    let ok = parts.iter().zip(groups).all(|(part, len)| {
        part.len() == len
            && part
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    });
    i32::from(ok)
}

const PET_MAX_FILE: i64 = 4 * 1024 * 1024;

/// Pick gate: 1 when size is in (0, 4 MiB] and a read stream exists.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_file_gate(size: f64, has_stream: bool) -> i32 {
    i32::from(size > 0.0 && size <= PET_MAX_FILE as f64 && has_stream)
}

/// Stream chunk gate: 1 while the running total stays within 4 MiB.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_chunk_gate(chunk_len: f64, current_len: f64) -> i32 {
    i32::from(chunk_len <= PET_MAX_FILE as f64 - current_len)
}

/// Image kind from the first bytes: 1 PNG signature, 2 JPEG SOI, else 0.
/// Length bounds are checked separately; fewer than 8 bytes decline to 0
/// only when the Dart length check would already reject.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_image_kind(head: Vec<i32>) -> i32 {
    const PNG: [i32; 8] = [137, 80, 78, 71, 13, 10, 26, 10];
    if head.len() >= 8 && head[..8] == PNG {
        return 1;
    }
    if head.len() >= 3 && head[0] == 255 && head[1] == 216 && head[2] == 255 {
        return 2;
    }
    0
}

/// Byte-length gate for decoded image input: 8..=4 MiB.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_bytes_gate(len: f64) -> i32 {
    i32::from(len >= 8.0 && len <= PET_MAX_FILE as f64)
}

/// Dimension gate: positive, each edge at most 4096, area at most 8 Mi pixels.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_dimensions_gate(width: f64, height: f64) -> i32 {
    i32::from(
        width > 0.0
            && height > 0.0
            && width <= 4096.0
            && height <= 4096.0
            && width * height <= (8 * 1024 * 1024) as f64,
    )
}

/// Thumbnail target size for a 24-edge box, Dart `round()` half-away,
/// each side at least 1. Declines non-positive input as [0, 0].
#[flutter_rust_bridge::frb(sync)]
pub fn pet_target_size(width: f64, height: f64) -> Vec<i32> {
    if !(width > 0.0 && height > 0.0) {
        return vec![0, 0];
    }
    let ratio = 24.0 / width.max(height);
    let tw = ((width * ratio).round() as i32).max(1);
    let th = ((height * ratio).round() as i32).max(1);
    vec![tw, th]
}

/// One quantized pixel: 0 transparent below alpha 128, else
/// 1 + r*36 + g*6 + b on the six-level cube (channel/51 rounded).
#[flutter_rust_bridge::frb(sync)]
pub fn pet_quantize(r: i32, g: i32, b: i32, a: i32) -> i32 {
    if a < 128 {
        return 0;
    }
    let q = |v: i32| (f64::from(v) / 51.0).round() as i32;
    1 + q(r) * 36 + q(g) * 6 + q(b)
}

/// Restored portrait gate: encoded length 768, 576 pixels, every pixel
/// at most 216, and at least one visible. Base64 decoding stays Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_restore_gate(encoded_len: i32, pixels: Vec<i32>) -> i32 {
    i32::from(
        encoded_len == 768
            && pixels.len() == 576
            && pixels.iter().all(|p| *p <= 216)
            && pixels.iter().any(|p| *p != 0),
    )
}

/// PetSize index by name, -1 unknown (Dart `byName` throw, caught there).
#[flutter_rust_bridge::frb(sync)]
pub fn pet_size_index(name: String) -> i32 {
    match name.as_str() {
        "small" => 0,
        "medium" => 1,
        "large" => 2,
        _ => -1,
    }
}

/// PetSpecies index by name, -1 unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_species_index(name: String) -> i32 {
    match name.as_str() {
        "mosskip" => 0,
        "emberbun" => 1,
        "tideling" => 2,
        "hatchling" => 3,
        _ => -1,
    }
}

/// Adopt gate: hatchling (3) needs an existing draft; others always pass.
#[flutter_rust_bridge::frb(sync)]
pub fn pet_adopt_code(species_index: i32, has_draft: bool) -> i32 {
    i32::from(species_index != 3 || has_draft)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn draft_keys_match_dart() {
        assert_eq!(draft_base_connection("a::profile:x".into()), "a");
        assert_eq!(draft_base_connection("a".into()), "a");
        // base64url("conn\0sess") unpadded, computed independently.
        assert_eq!(
            draft_namespaced_key("composer_draft".into(), "conn".into(), "sess".into()),
            "composer_draft.Y29ubgBzZXNz"
        );
        assert_eq!(
            draft_legacy_owner_key("conn".into()),
            "composer_draft_legacy_owner.Y29ubg"
        );
        assert_eq!(
            draft_alias_key("composer_draft.abc".into()),
            "composer_draft_alias.abc"
        );
        assert_eq!(draft_alias_key("short".into()), "");
        assert_eq!(
            draft_is_local_key("local-draft/01234567-89ab-cdef-0123-456789abcdef".into()),
            1
        );
        assert_eq!(
            draft_is_local_key("local-draft/01234567-89AB-cdef-0123-456789abcdef".into()),
            0
        );
        assert_eq!(draft_is_local_key("server-id".into()), 0);
    }

    #[test]
    fn pet_decisions_match_dart() {
        assert_eq!(pet_file_gate(1.0, true), 1);
        assert_eq!(pet_file_gate(0.0, true), 0);
        assert_eq!(pet_chunk_gate(10.0, PET_MAX_FILE as f64), 0);
        assert_eq!(pet_image_kind(vec![137, 80, 78, 71, 13, 10, 26, 10]), 1);
        assert_eq!(pet_image_kind(vec![255, 216, 255, 0, 0, 0, 0, 0]), 2);
        assert_eq!(pet_image_kind(vec![1, 2, 3, 4, 5, 6, 7, 8]), 0);
        assert_eq!(pet_dimensions_gate(4096.0, 2048.0), 1);
        assert_eq!(pet_dimensions_gate(4096.0, 4096.0), 0);
        assert_eq!(pet_target_size(100.0, 50.0), vec![24, 12]);
        assert_eq!(pet_target_size(3.0, 1000.0), vec![1, 24]);
        assert_eq!(pet_quantize(255, 0, 0, 255), 1 + 5 * 36);
        assert_eq!(pet_quantize(255, 0, 0, 127), 0);
        assert_eq!(pet_restore_gate(768, vec![1; 576]), 1);
        assert_eq!(pet_restore_gate(768, vec![0; 576]), 0);
        assert_eq!(pet_size_index("medium".into()), 1);
        assert_eq!(pet_species_index("hatchling".into()), 3);
        assert_eq!(pet_adopt_code(3, false), 0);
        assert_eq!(pet_adopt_code(0, false), 1);
    }
}
