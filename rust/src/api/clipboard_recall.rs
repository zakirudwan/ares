//! Windows clipboard BMP header validation and composer prompt-recall plans.
//!
//! Image decode/encode, editor state, widgets and Dart originals stay in Dart.

const BUDGET: i64 = 64 * 1024 * 1024;

fn u16le(b: &[u8], o: usize) -> i64 {
    i64::from(u16::from_le_bytes([b[o], b[o + 1]]))
}
fn u32le(b: &[u8], o: usize) -> i64 {
    i64::from(u32::from_le_bytes([b[o], b[o + 1], b[o + 2], b[o + 3]]))
}
fn i32le(b: &[u8], o: usize) -> i64 {
    i64::from(i32::from_le_bytes([b[o], b[o + 1], b[o + 2], b[o + 3]]))
}

/// Clipboard image plan from the first bytes plus the total length:
/// 0 pass through unchanged, 1 admitted BMP transport to decode,
/// -1 invalid clipboard bitmap. Mirrors the Dart header guards exactly,
/// including the 64 MiB budget and exact extent checks.
#[flutter_rust_bridge::frb(sync)]
pub fn bmp_clipboard_plan(header: Vec<u8>, total_len: f64) -> i32 {
    if !total_len.is_finite() || total_len.fract() != 0.0 || total_len < 0.0 {
        return -1;
    }
    let total = total_len as i64;
    if total < 2 || header.len() < 2 || header[0] != 0x42 || header[1] != 0x4d {
        return 0;
    }
    if !(54..=BUDGET).contains(&total) || header.len() < 54 {
        return -1;
    }
    let b = &header;
    let width = i32le(b, 18);
    let height = i32le(b, 22).abs();
    let depth = u16le(b, 28);
    let offset = u32le(b, 10);
    if u32le(b, 14) != 40
        || u16le(b, 26) != 1
        || (depth != 24 && depth != 32)
        || u32le(b, 30) != 0
        || u32le(b, 46) != 0
        || width <= 0
        || height <= 0
        || width > BUDGET / 4
        || height > BUDGET / (width * 4)
        || offset != 54
    {
        return -1;
    }
    let stride = ((width * depth + 31) / 32) * 4;
    let size = stride * height;
    if size > BUDGET
        || offset + size != total
        || u32le(b, 2) != total
        || (u32le(b, 34) != 0 && u32le(b, 34) != size)
    {
        return -1;
    }
    1
}

/// Indices of history prompts whose trim is non-empty, in order.
/// Declines with [-1] on any non-ASCII prompt so Dart keeps Unicode trim.
#[flutter_rust_bridge::frb(sync)]
pub fn recall_history_indices(prompts: Vec<String>) -> Vec<i32> {
    let mut kept = Vec::new();
    for (i, p) in prompts.iter().enumerate() {
        if !p.is_ascii() {
            return vec![-1];
        }
        // Dart ASCII trim set includes VT (0x0B) and FF (0x0C).
        if p.trim_matches(|c: char| matches!(c, ' ' | '\t' | '\n' | '\r' | '\x0b' | '\x0c'))
            .is_empty()
        {
            continue;
        }
        kept.push(i as i32);
    }
    kept
}

/// One recall step: [new position, text index or -1 for empty, clear after].
/// Position clamps into 0..=count exactly like the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn recall_step_plan(up: bool, position: i32, count: i32) -> Vec<i32> {
    let next = (position + if up { -1 } else { 1 }).clamp(0, count.max(0));
    vec![
        next,
        if next < count { next } else { -1 },
        i32::from(next == count),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bmp(width: i32, height: i32, depth: u16) -> (Vec<u8>, f64) {
        let stride = ((width * i32::from(depth) + 31) / 32) * 4;
        let size = stride * height.abs();
        let total = 54 + size;
        let mut h = vec![0u8; 54];
        h[0] = 0x42;
        h[1] = 0x4d;
        h[2..6].copy_from_slice(&total.to_le_bytes());
        h[10..14].copy_from_slice(&54u32.to_le_bytes());
        h[14..18].copy_from_slice(&40u32.to_le_bytes());
        h[18..22].copy_from_slice(&width.to_le_bytes());
        h[22..26].copy_from_slice(&height.to_le_bytes());
        h[26..28].copy_from_slice(&1u16.to_le_bytes());
        h[28..30].copy_from_slice(&depth.to_le_bytes());
        (h, f64::from(total))
    }

    #[test]
    fn bmp_plan_matches_dart_guards() {
        assert_eq!(bmp_clipboard_plan(vec![], 0.0), 0);
        assert_eq!(bmp_clipboard_plan(vec![0x89, 0x50], 100.0), 0);
        let (h, total) = bmp(2, 2, 24);
        assert_eq!(bmp_clipboard_plan(h.clone(), total), 1);
        let (h2, total2) = bmp(3, -1, 32);
        assert_eq!(bmp_clipboard_plan(h2, total2), 1);
        assert_eq!(bmp_clipboard_plan(h.clone(), total + 4.0), -1);
        assert_eq!(bmp_clipboard_plan(h, 53.0), -1);
        let (mut bad, t) = bmp(2, 2, 8);
        assert_eq!(bmp_clipboard_plan(bad.clone(), t), -1);
        bad[10] = 55;
        assert_eq!(bmp_clipboard_plan(bad, t), -1);
    }

    #[test]
    fn recall_plans_match_dart() {
        assert_eq!(
            recall_history_indices(vec![" a ".into(), "  ".into(), "\x0b".into(), "b".into()]),
            vec![0, 3]
        );
        assert_eq!(recall_history_indices(vec!["é".into()]), vec![-1]);
        assert_eq!(recall_step_plan(true, 3, 3), vec![2, 2, 0]);
        assert_eq!(recall_step_plan(false, 2, 3), vec![3, -1, 1]);
        assert_eq!(recall_step_plan(true, 0, 3), vec![0, 0, 0]);
    }
}
