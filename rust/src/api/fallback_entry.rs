//! Fallback entry completeness and metadata plans.
//!
//! The frozen entry map, credential metadata and Dart
//! originals stay in Dart as fallback. Only the complete
//! and has-metadata decisions move. Provider and model
//! values are never trimmed or reconstructed here; the
//! plan only reports whether the trimmed forms are empty.

/// Fallback entry plan as [complete, has_metadata] codes
/// 0 or 1. Declines with [-1] on non-ASCII provider or
/// model so Dart Unicode trim stays authoritative.
#[flutter_rust_bridge::frb(sync)]
pub fn fallback_entry_plan(
    provider: String,
    model: String,
    keys: Vec<String>,
) -> Vec<i32> {
    if !provider.is_ascii() || !model.is_ascii() {
        return vec![-1];
    }
    let complete = !provider.trim().is_empty() && !model.trim().is_empty();
    let has_metadata = keys.iter().any(|k| k != "provider" && k != "model");
    vec![complete as i32, has_metadata as i32]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fallback_entry_matches_dart() {
        let base = vec!["provider".to_string(), "model".to_string()];
        assert_eq!(
            fallback_entry_plan("p".into(), "m".into(), base.clone()),
            vec![1, 0]
        );
        assert_eq!(
            fallback_entry_plan(" ".into(), "m".into(), base.clone()),
            vec![0, 0]
        );
        assert_eq!(
            fallback_entry_plan("p".into(), "".into(), base),
            vec![0, 0]
        );
        let mut extra = vec!["provider".to_string(), "model".to_string()];
        extra.push("api_key".to_string());
        assert_eq!(
            fallback_entry_plan("p".into(), "m".into(), extra),
            vec![1, 1]
        );
        assert_eq!(
            fallback_entry_plan("pé".into(), "m".into(), vec![]),
            vec![-1]
        );
    }
}
