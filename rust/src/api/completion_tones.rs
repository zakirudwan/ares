//! Completion tone WAV synthesis.
//!
//! Byte-identical port of the Dart original: only IEEE-754
//! addition, subtraction, multiplication, division and rounding
//! are used (the sine is a polynomial, not the platform math
//! library), so the same bytes come out everywhere. Dart keeps
//! the original as fallback; an unknown tone index declines
//! with an empty vec.

const SAMPLE_RATE: u32 = 22050;
const ATTACK: f64 = 0.006;
const FADE_OUT: f64 = 0.025;
const PEAK: f64 = 0.42;
const PI: f64 = std::f64::consts::PI;

struct Note {
    frequency: f64,
    start: f64,
    length: f64,
    gain: f64,
}

const fn note(frequency: f64, start: f64, length: f64) -> Note {
    Note {
        frequency,
        start,
        length,
        gain: 1.0,
    }
}

const CHIME: &[Note] = &[note(1046.5, 0.0, 0.30)];
const MAIL: &[Note] = &[note(880.0, 0.0, 0.16), note(1318.5, 0.12, 0.22)];
const REMINDER: &[Note] = &[
    note(784.0, 0.0, 0.14),
    note(987.77, 0.11, 0.14),
    Note {
        frequency: 1174.66,
        start: 0.22,
        length: 0.2,
        gain: 0.9,
    },
];

fn sin(x: f64) -> f64 {
    let two_pi = 2.0 * PI;
    let mut r = x - two_pi * (x / two_pi).round();
    if r > PI / 2.0 {
        r = PI - r;
    }
    if r < -PI / 2.0 {
        r = -PI - r;
    }
    let r2 = r * r;
    // Horner form of r - r^3/3! + r^5/5! - ... - r^15/15!.
    let mut sum = -1.0 / 1307674368000.0;
    sum = sum * r2 + 1.0 / 6227020800.0;
    sum = sum * r2 - 1.0 / 39916800.0;
    sum = sum * r2 + 1.0 / 362880.0;
    sum = sum * r2 - 1.0 / 5040.0;
    sum = sum * r2 + 1.0 / 120.0;
    sum = sum * r2 - 1.0 / 6.0;
    sum = sum * r2 + 1.0;
    sum * r
}

/// The tone as a complete WAV file (RIFF, PCM, no metadata
/// chunks). Tone index follows the Dart enum order: 0 chime,
/// 1 mail, 2 reminder. Anything else declines with [].
#[flutter_rust_bridge::frb(sync)]
pub fn completion_tone_wav(tone_index: i32) -> Vec<u8> {
    let notes = match tone_index {
        0 => CHIME,
        1 => MAIL,
        2 => REMINDER,
        _ => return Vec::new(),
    };
    let mut seconds = 0.0f64;
    for n in notes {
        let end = n.start + n.length;
        if end > seconds {
            seconds = end;
        }
    }
    let count = (seconds * SAMPLE_RATE as f64).round() as usize;
    let mut samples = vec![0i16; count];
    for (index, sample) in samples.iter_mut().enumerate() {
        let t = index as f64 / SAMPLE_RATE as f64;
        let mut value = 0.0f64;
        for n in notes {
            let local = t - n.start;
            if local < 0.0 || local >= n.length {
                continue;
            }
            let attack = if local < ATTACK {
                local / ATTACK
            } else {
                1.0
            };
            // Quadratic decay to zero at the end of the note.
            let remaining = 1.0 - local / n.length;
            let level = attack * remaining * remaining * n.gain;
            let phase = 2.0 * PI * n.frequency * local;
            // The fundamental with a quiet octave for a bell-like colour.
            value += level * (sin(phase) + 0.18 * sin(2.0 * phase));
        }
        let tail = seconds - t;
        if tail < FADE_OUT {
            value *= tail / FADE_OUT;
        }
        let scaled = (value * PEAK * 32767.0).round();
        *sample = scaled.clamp(-32768.0, 32767.0) as i16;
    }
    if count > 0 {
        samples[0] = 0;
    }
    wav(&samples)
}

fn wav(samples: &[i16]) -> Vec<u8> {
    let channels: u16 = 1;
    let bits: u16 = 16;
    let block_align = channels * bits / 8;
    let data_bytes = (samples.len() * block_align as usize) as u32;
    let mut out = Vec::with_capacity(44 + data_bytes as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data_bytes).to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&channels.to_le_bytes());
    out.extend_from_slice(&SAMPLE_RATE.to_le_bytes());
    out.extend_from_slice(&(SAMPLE_RATE * block_align as u32).to_le_bytes());
    out.extend_from_slice(&block_align.to_le_bytes());
    out.extend_from_slice(&bits.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());
    for sample in samples {
        out.extend_from_slice(&sample.to_le_bytes());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::completion_tone_wav;

    fn sums(bytes: &[u8]) -> (usize, u64, u64) {
        let mut sum = 0u64;
        let mut weighted = 0u64;
        for (index, byte) in bytes.iter().enumerate() {
            sum += *byte as u64;
            weighted += *byte as u64 * (index as u64 + 1);
        }
        (bytes.len(), sum, weighted)
    }

    #[test]
    fn golden_bytes_match_dart_original() {
        // Length, byte sum and weighted sum recorded from the
        // Dart original for each tone.
        assert_eq!(sums(&completion_tone_wav(0)), (13274, 1646731, 10772075365));
        assert_eq!(sums(&completion_tone_wav(1)), (15038, 1889133, 14010701031));
        assert_eq!(sums(&completion_tone_wav(2)), (18566, 2330477, 21453660898));
    }

    #[test]
    fn header_and_decline() {
        let wav = completion_tone_wav(0);
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(&wav[44..46], &[0, 0]);
        assert!(completion_tone_wav(3).is_empty());
        assert!(completion_tone_wav(-1).is_empty());
    }
}
