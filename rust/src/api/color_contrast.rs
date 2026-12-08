//! WCAG colour-contrast decisions for the imported-theme palette.
//! Dart keeps ThemeData/Color objects and the original implementations
//! as fallback. Channels are opaque sRGB doubles in 0..=1, exactly as
//! Flutter Color exposes them; Dart declines (falls back) whenever any
//! colour is translucent, so alpha never enters the math here.

fn luminance(r: f64, g: f64, b: f64) -> f64 {
    fn channel(value: f64) -> f64 {
        if value <= 0.04045 {
            value / 12.92
        } else {
            ((value + 0.055) / 1.055).powf(2.4)
        }
    }
    0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
}

fn ratio(fg: [f64; 3], bg: [f64; 3]) -> f64 {
    let a = luminance(fg[0], fg[1], fg[2]);
    let b = luminance(bg[0], bg[1], bg[2]);
    let (lighter, darker) = if a >= b { (a, b) } else { (b, a) };
    (lighter + 0.05) / (darker + 0.05)
}

/// contrastRatio: WCAG ratio between two opaque colours.
#[flutter_rust_bridge::frb(sync)]
pub fn contrast_ratio(fr: f64, fg: f64, fb: f64, br: f64, bg: f64, bb: f64) -> f64 {
    ratio([fr, fg, fb], [br, bg, bb])
}

/// foregroundFor: 0 black, 1 white, whichever contrasts more.
#[flutter_rust_bridge::frb(sync)]
pub fn foreground_code(r: f64, g: f64, b: f64) -> i32 {
    if ratio([0.0, 0.0, 0.0], [r, g, b]) >= ratio([1.0, 1.0, 1.0], [r, g, b]) {
        0
    } else {
        1
    }
}

fn rgb(values: &[f64]) -> Option<[f64; 3]> {
    if values.len() == 3 && values.iter().all(|v| v.is_finite()) {
        Some([values[0], values[1], values[2]])
    } else {
        None
    }
}

fn surfaces(values: &[f64]) -> Option<Vec<[f64; 3]>> {
    if values.is_empty() || !values.len().is_multiple_of(3) || !values.iter().all(|v| v.is_finite()) {
        return None;
    }
    Some(
        values.as_chunks::<3>().0.to_vec(),
    )
}

fn lerp(from: [f64; 3], to: [f64; 3], t: f64) -> [f64; 3] {
    [
        from[0] + (to[0] - from[0]) * t,
        from[1] + (to[1] - from[1]) * t,
        from[2] + (to[2] - from[2]) * t,
    ]
}

/// Color.alphaBlend(tint at alpha, opaque surface), per channel.
fn over(tint: [f64; 3], alpha: f64, surface: [f64; 3]) -> [f64; 3] {
    [
        tint[0] * alpha + surface[0] * (1.0 - alpha),
        tint[1] * alpha + surface[1] * (1.0 - alpha),
        tint[2] * alpha + surface[2] * (1.0 - alpha),
    ]
}

/// Shared 32-step search: 0 keep ink, 1..=32 lerp step toward target,
/// 33 target itself, -1 decline (ragged or non-finite input).
fn search<F: Fn([f64; 3]) -> bool>(ink: [f64; 3], target: [f64; 3], passes: F) -> i32 {
    if passes(ink) {
        return 0;
    }
    for step in 1..=32 {
        if passes(lerp(ink, target, step as f64 / 32.0)) {
            return step;
        }
    }
    33
}

/// _legible: ink must clear 4.5:1 on every surface.
#[flutter_rust_bridge::frb(sync)]
pub fn legible_step(ink: Vec<f64>, surfaces_flat: Vec<f64>, target: Vec<f64>) -> i32 {
    let (Some(ink), Some(surfaces), Some(target)) =
        (rgb(&ink), surfaces(&surfaces_flat), rgb(&target))
    else {
        return -1;
    };
    search(ink, target, |color| {
        surfaces.iter().all(|s| ratio(color, *s) >= 4.5)
    })
}

/// _readableStatus: plain + tinted surfaces plus its own 16% badge wash
/// over each plain surface.
#[flutter_rust_bridge::frb(sync)]
pub fn status_step(
    ink: Vec<f64>,
    plain_flat: Vec<f64>,
    tinted_flat: Vec<f64>,
    target: Vec<f64>,
) -> i32 {
    let (Some(ink), Some(plain), Some(target)) = (rgb(&ink), surfaces(&plain_flat), rgb(&target))
    else {
        return -1;
    };
    let tinted = if tinted_flat.is_empty() {
        Vec::new()
    } else {
        match surfaces(&tinted_flat) {
            Some(t) => t,
            None => return -1,
        }
    };
    search(ink, target, |color| {
        plain.iter().chain(tinted.iter()).all(|s| ratio(color, *s) >= 4.5)
            && plain
                .iter()
                .all(|s| ratio(color, over(color, 0.16, *s)) >= 4.5)
    })
}

/// readableAccent: accent must clear 4.5:1 on each plain surface and on
/// the accent/error tints (16%/18%/16%) over each of them. Step 32 is
/// the target itself, exactly like the Dart loop.
#[flutter_rust_bridge::frb(sync)]
pub fn accent_step(start: Vec<f64>, error: Vec<f64>, plain_flat: Vec<f64>, target: Vec<f64>) -> i32 {
    let (Some(start), Some(error), Some(plain), Some(target)) = (
        rgb(&start),
        rgb(&error),
        surfaces(&plain_flat),
        rgb(&target),
    ) else {
        return -1;
    };
    let passes = |accent: [f64; 3]| {
        plain.iter().all(|surface| {
            ratio(accent, *surface) >= 4.5
                && ratio(accent, over(accent, 0.16, *surface)) >= 4.5
                && ratio(accent, over(accent, 0.18, *surface)) >= 4.5
                && ratio(accent, over(error, 0.16, *surface)) >= 4.5
        })
    };
    if passes(start) {
        return 0;
    }
    for step in 1..=32 {
        if passes(lerp(start, target, step as f64 / 32.0)) {
            return step;
        }
    }
    32
}

/// _hostable: 0 keep surface, 1..=32 lerp step toward background,
/// 33 background itself, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn hostable_step(surface: Vec<f64>, background: Vec<f64>, target: Vec<f64>) -> i32 {
    let (Some(surface), Some(background), Some(target)) =
        (rgb(&surface), rgb(&background), rgb(&target))
    else {
        return -1;
    };
    if ratio(target, surface) >= 4.5 {
        return 0;
    }
    let goal = ratio(target, background).clamp(4.5, 7.0);
    for step in 1..=32 {
        if ratio(target, lerp(surface, background, step as f64 / 32.0)) >= goal {
            return step;
        }
    }
    33
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn contrast_decisions() {
        // Black on white is 21:1, identical colours 1:1.
        assert!((contrast_ratio(0.0, 0.0, 0.0, 1.0, 1.0, 1.0) - 21.0).abs() < 1e-9);
        assert!((contrast_ratio(0.5, 0.5, 0.5, 0.5, 0.5, 0.5) - 1.0).abs() < 1e-12);
        assert_eq!(foreground_code(1.0, 1.0, 1.0), 0);
        assert_eq!(foreground_code(0.0, 0.0, 0.0), 1);
        // Black ink on white already passes; white on white must move
        // all the way to the black target.
        assert_eq!(
            legible_step(vec![0.0, 0.0, 0.0], vec![1.0, 1.0, 1.0], vec![0.0, 0.0, 0.0]),
            0
        );
        let step = legible_step(vec![1.0, 1.0, 1.0], vec![1.0, 1.0, 1.0], vec![0.0, 0.0, 0.0]);
        assert!((1..=32).contains(&step));
        assert_eq!(legible_step(vec![0.0], vec![1.0, 1.0, 1.0], vec![0.0, 0.0, 0.0]), -1);
        assert_eq!(
            legible_step(vec![f64::NAN, 0.0, 0.0], vec![1.0, 1.0, 1.0], vec![0.0, 0.0, 0.0]),
            -1
        );
    }

    #[test]
    fn palette_searches() {
        let white = vec![1.0, 1.0, 1.0];
        let black = vec![0.0, 0.0, 0.0];
        // Hostable: white surface on white background with black text stays.
        assert_eq!(hostable_step(white.clone(), white.clone(), black.clone()), 0);
        // Black surface in a white theme must move toward the background.
        let step = hostable_step(black.clone(), white.clone(), black.clone());
        assert!((1..=33).contains(&step));
        // Status/accent searches decline ragged input.
        assert_eq!(status_step(black.clone(), white.clone(), vec![0.5], black.clone()), -1);
        assert_eq!(accent_step(black.clone(), vec![1.0, 0.0, 0.0], white.clone(), black.clone()), 0);
        let step = status_step(white.clone(), white.clone(), vec![], black.clone());
        assert!((1..=33).contains(&step));
    }
}
