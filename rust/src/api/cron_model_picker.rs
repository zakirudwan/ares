//! Cron model picker decisions from
//! `lib/core/widgets/cron_model_picker.dart`.
//!
//! Widget tree, l10n text, slug/model/baseUrl strings, JSON encode/decode
//! and every side effect stay Dart; Dart computes type checks, emptiness
//! and equality, encodes ConnectionState with an explicit switch (never
//! raw `.index`) and keeps the original expression as fallback. Unknown
//! state codes decline with -1 so Dart falls back.

/// Providers gate: 1 = iterate discovered providers, 0 = default +
/// selected pin only (data null or `providers` not a List).
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_providers_code(providers_is_list: bool) -> i64 {
    if providers_is_list { 1 } else { 0 }
}

/// Slug source: 0 = use `provider['slug']`, 1 = fall back to
/// `provider['id']`. Only null falls back; empty or non-string slug
/// stays and is rejected by the row gate, exactly as Dart `??`.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_slug_source_code(has_slug_nonnull: bool) -> i64 {
    if has_slug_nonnull { 0 } else { 1 }
}

/// Provider row: 1 = walk its models, 0 = skip. Slug falls back
/// `slug ?? id` in Dart before these flags; empty slug or non-List
/// models skip the whole provider.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_provider_row_code(
    slug_is_string: bool,
    slug_empty: bool,
    models_is_list: bool,
) -> i64 {
    if slug_is_string && !slug_empty && models_is_list {
        1
    } else {
        0
    }
}

/// Model entry shape: 0 = bare string entry, 1 = Map entry (read `id`
/// in Dart), 2 = anything else (model null, row dropped next).
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_model_entry_code(entry_is_string: bool, entry_is_map: bool) -> i64 {
    if entry_is_string && entry_is_map {
        -1
    } else if entry_is_string {
        0
    } else if entry_is_map {
        1
    } else {
        2
    }
}

/// Model row: 1 = add choice, 0 = skip (non-string or empty model).
/// Duplicate keys overwrite in Dart map order, untouched here.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_model_row_code(model_is_string: bool, model_empty: bool) -> i64 {
    if model_is_string && !model_empty { 1 } else { 0 }
}

/// Selected-pin label parts bitmask for `putIfAbsent`: bit0 = pair
/// label (model or provider non-empty), bit1 = baseUrl label. Both
/// clear joins to the empty string, exactly as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_selected_label_code(
    model_empty: bool,
    provider_empty: bool,
    base_url_empty: bool,
) -> i64 {
    let mut code = 0;
    if !model_empty || !provider_empty {
        code |= 1;
    }
    if !base_url_empty {
        code |= 2;
    }
    code
}

/// Dropdown onChanged: 1 = handler attached, 0 = null (disabled).
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_dropdown_enabled_code(enabled: bool) -> i64 {
    if enabled { 1 } else { 0 }
}

/// Change guard: 0 = return (null value or same as selected, equality
/// computed in Dart), 1 = decode route and call onChanged.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_change_code(value_null: bool, value_equals_selected: bool) -> i64 {
    if value_null || value_equals_selected {
        0
    } else {
        1
    }
}

/// Progress bar: state 0=none, 1=waiting, 2=active, 3=done (Dart
/// switch); 1 = show LinearProgressIndicator (not done), 0 = hide.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_progress_code(state_code: i64) -> i64 {
    match state_code {
        0..=2 => 1,
        3 => 0,
        _ => -1,
    }
}

/// Error block: 1 = error text + retry button, 0 = hide. Independent
/// of progress: error and not-done can show together, as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cmp_error_code(has_error: bool) -> i64 {
    if has_error { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cmp_codes() {
        assert_eq!(cmp_slug_source_code(true), 0);
        assert_eq!(cmp_slug_source_code(false), 1);

        assert_eq!(cmp_providers_code(true), 1);
        assert_eq!(cmp_providers_code(false), 0);

        for s in [false, true] {
            for e in [false, true] {
                for m in [false, true] {
                    assert_eq!(
                        cmp_provider_row_code(s, e, m),
                        if s && !e && m { 1 } else { 0 }
                    );
                }
            }
        }

        assert_eq!(cmp_model_entry_code(true, false), 0);
        assert_eq!(cmp_model_entry_code(true, true), -1);
        assert_eq!(cmp_model_entry_code(false, true), 1);
        assert_eq!(cmp_model_entry_code(false, false), 2);

        for s in [false, true] {
            for e in [false, true] {
                assert_eq!(cmp_model_row_code(s, e), if s && !e { 1 } else { 0 });
            }
        }

        for m in [false, true] {
            for p in [false, true] {
                for b in [false, true] {
                    let want = (if !m || !p { 1 } else { 0 }) | (if b { 0 } else { 2 });
                    assert_eq!(cmp_selected_label_code(m, p, b), want);
                }
            }
        }

        assert_eq!(cmp_dropdown_enabled_code(true), 1);
        assert_eq!(cmp_dropdown_enabled_code(false), 0);

        for n in [false, true] {
            for eq in [false, true] {
                assert_eq!(cmp_change_code(n, eq), if n || eq { 0 } else { 1 });
            }
        }

        for s in 0..=3 {
            assert_eq!(cmp_progress_code(s), if s == 3 { 0 } else { 1 });
        }
        assert_eq!(cmp_progress_code(4), -1);
        assert_eq!(cmp_progress_code(-1), -1);

        assert_eq!(cmp_error_code(true), 1);
        assert_eq!(cmp_error_code(false), 0);
    }
}
